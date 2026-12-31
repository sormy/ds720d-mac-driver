import Foundation
import ImageIO
import PDFKit
import Testing

@testable import ESCL

private let scanner = ScannerDescription(
    name: "Test Scanner", serialNumber: "123", maxArea: ScanArea(x: 0, y: 0, width: 2550, height: 9600),
    maxDuplexHeight: 4800,
    resolutions: [100, 300, 600], id: UUID())

private actor FakeFeeder: DocumentFeeder {
    struct ScanFailed: Error {}

    private var current: FeederState
    private let failsScanning: Bool
    private(set) var settings: [ScanSettings] = []

    init(_ state: FeederState = .loaded, failsScanning: Bool = false) {
        current = state
        self.failsScanning = failsScanning
    }

    func state() -> FeederState { current }

    func scanSheet(_ settings: ScanSettings) throws -> [PageImage] {
        if failsScanning { throw ScanFailed() }
        self.settings.append(settings)
        current = .empty
        let bytesPerRow = [ColorMode.blackAndWhite: 2, .grayscale: 16, .color: 48][settings.colorMode]!
        let page = PageImage(
            width: 16, height: 8, resolution: settings.resolution, colorMode: settings.colorMode,
            pixels: Data(repeating: 0, count: bytesPerRow * 8))
        return Array(repeating: page, count: settings.isDuplex ? 2 : 1)
    }
}

private func request(_ method: String, _ path: String, _ body: String = "") -> HTTPRequest {
    HTTPRequest(method: method, path: path, body: Data(body.utf8))
}

private func settingsXML(
    mode: ColorMode = .color, duplex: Bool = false, format: String = "image/jpeg", width: Int = 2550,
    height: Int = 3300,
    x: Int = 10, y: Int = 20
) -> String {
    """
    <scan:ScanSettings xmlns:scan="urn:s" xmlns:pwg="urn:p"><pwg:ScanRegions><pwg:ScanRegion>
    <pwg:Height>\(height)</pwg:Height><pwg:Width>\(width)</pwg:Width>
    <pwg:XOffset>\(x)</pwg:XOffset><pwg:YOffset>\(y)</pwg:YOffset></pwg:ScanRegion></pwg:ScanRegions>
    <scan:DocumentFormatExt>\(format)</scan:DocumentFormatExt><scan:ColorMode>\(mode.rawValue)</scan:ColorMode>
    <scan:XResolution>299</scan:XResolution><scan:Duplex>\(duplex)</scan:Duplex></scan:ScanSettings>
    """
}

private func createJob(_ service: ScanService, _ xml: String) async throws -> String {
    let response = await service.respond(to: request("POST", "/eSCL/ScanJobs", xml))
    #expect(response.status == .created)
    return try #require(response.headers["Location"])
}

@Test(arguments: [false, true]) func jobDeliversEveryPageThenEnds(isDuplex: Bool) async throws {
    let feeder = FakeFeeder()
    let service = ScanService(scanner: scanner, feeder: feeder)
    let job = try await createJob(service, settingsXML(duplex: isDuplex))
    for _ in 0..<(isDuplex ? 2 : 1) {
        #expect(await service.respond(to: request("GET", job + "/NextDocument")).status == .ok)
    }
    #expect(await service.respond(to: request("GET", job + "/NextDocument")).status == .notFound)
    let expected = ScanSettings(
        area: ScanArea(x: 10, y: 20, width: 2540, height: 3300), resolution: 300, colorMode: .color,
        isDuplex: isDuplex)
    #expect(await feeder.settings == [expected])
}

@Test(arguments: ColorMode.allCases) func documentsKeepSizeAndResolution(mode: ColorMode) async throws {
    for format in DocumentFormat.allCases {
        let service = ScanService(scanner: scanner, feeder: FakeFeeder())
        let job = try await createJob(service, settingsXML(mode: mode, format: format.rawValue))
        let response = await service.respond(to: request("GET", job + "/NextDocument"))
        #expect(response.headers["Content-Type"] == format.rawValue)
        switch format {
        case .jpeg:
            let source = try #require(CGImageSourceCreateWithData(response.body as CFData, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect((image.width, image.height) == (16, 8))
        case .pdf:
            let page = try #require(PDFDocument(data: response.body)?.page(at: 0))
            #expect(abs(page.bounds(for: .mediaBox).width - 16 * 72 / 300) < 0.01)
        }
    }
}

@Test(arguments: [
    (FeederState.empty, "ScannerAdfEmpty", "Idle"), (.jammed, "ScannerAdfJam", "Stopped"),
    (.coverOpen, "ScannerAdfHatchOpen", "Stopped"),
])
func feederThatCannotScanIsReported(state: FeederState, adfState: String, scannerState: String) async {
    let service = ScanService(scanner: scanner, feeder: FakeFeeder(state))
    #expect(await service.respond(to: request("POST", "/eSCL/ScanJobs", settingsXML())).status == .conflict)
    let status = await service.respond(to: request("GET", "/eSCL/ScannerStatus"))
    let text = String(decoding: status.body, as: UTF8.self)
    #expect(text.contains(adfState) && text.contains("<pwg:State>\(scannerState)<"))
}

@Test func abandonedJobDoesNotKeepTheScannerBusy() async throws {
    let service = ScanService(scanner: scanner, feeder: FakeFeeder(), abandonedJobLifetime: .zero)
    _ = try await createJob(service, settingsXML())
    let status = await service.respond(to: request("GET", "/eSCL/ScannerStatus"))
    #expect(String(decoding: status.body, as: UTF8.self).contains("<pwg:State>Idle<"))
}

@Test func failedScanEndsTheJob() async throws {
    let service = ScanService(scanner: scanner, feeder: FakeFeeder(failsScanning: true))
    let job = try await createJob(service, settingsXML())
    #expect(await service.respond(to: request("GET", job + "/NextDocument")).status == .internalError)
    #expect(await service.respond(to: request("GET", job + "/NextDocument")).status == .notFound)
}

@Test func statusTracksTheJob() async throws {
    let service = ScanService(scanner: scanner, feeder: FakeFeeder())
    func jobState() async throws -> String? {
        let status = await service.respond(to: request("GET", "/eSCL/ScannerStatus"))
        return try XMLDocument(data: status.body).nodes(forXPath: "//*[local-name()='JobState']").first?
            .stringValue
    }
    #expect(try await jobState() == nil)
    let job = try await createJob(service, settingsXML())
    #expect(try await jobState() == "Processing")
    _ = await service.respond(to: request("GET", job + "/NextDocument"))
    #expect(try await jobState() == "Completed")
    #expect(await service.respond(to: request("DELETE", job)).status == .ok)
    #expect(try await jobState() == nil)
}

@Test func capabilitiesAreWellFormed() async throws {
    let service = ScanService(scanner: scanner, feeder: FakeFeeder())
    let response = await service.respond(to: request("GET", "/eSCL/ScannerCapabilities"))
    let document = try XMLDocument(data: response.body)
    #expect(try document.nodes(forXPath: "//*[local-name()='DiscreteResolution']").count == 6)
}

@Test(arguments: [("GET", "/"), ("GET", "/eSCL/ScanJobs/x/NextDocument"), ("DELETE", "/eSCL/ScanJobs/x")])
func unknownResourcesAreNotFound(method: String, path: String) async {
    let service = ScanService(scanner: scanner, feeder: FakeFeeder())
    #expect(await service.respond(to: request(method, path)).status == .notFound)
}

@Test(arguments: [(false, 9580), (true, 4780)])
func heightIsLimitedByDuplex(isDuplex: Bool, height: Int) throws {
    let xml = settingsXML(duplex: isDuplex, height: 20000)
    let request = try ScanRequest(xml: Data(xml.utf8), scanner: scanner)
    #expect(request.settings.area.height == height)
}

@Test(arguments: [
    (width: 2480, height: 3508, expectedWidth: 2550, expectedHeight: 9600),
    (width: 2550, height: 3300, expectedWidth: 2550, expectedHeight: 9600),
    (width: 2550, height: 9600, expectedWidth: 2550, expectedHeight: 9600),
    (width: 1748, height: 2480, expectedWidth: 1748, expectedHeight: 9600),
])
func paperSizesDoNotCutTheSheetLength(
    width: Int, height: Int, expectedWidth: Int, expectedHeight: Int
) throws {
    let xml = settingsXML(width: width, height: height, x: 0, y: 0)
    let area = try ScanRequest(xml: Data(xml.utf8), scanner: scanner).settings.area
    #expect(area == ScanArea(x: 0, y: 0, width: expectedWidth, height: expectedHeight))
}

@Test func malformedSettingsAreRejected() async {
    let service = ScanService(scanner: scanner, feeder: FakeFeeder())
    #expect(await service.respond(to: request("POST", "/eSCL/ScanJobs", "<broken")).status == .badRequest)
}

@Test(arguments: [
    ("GET / HTTP/1.1\r\n", HTTPRequest.Parsed.incomplete),
    ("POST /a HTTP/1.1\r\nContent-Length: 4\r\n\r\nabc", .incomplete),
    ("POST /a HTTP/1.1\r\ncontent-length: 3\r\n\r\nabc", .complete(request("POST", "/a", "abc"))),
    ("nonsense\r\n\r\n", .malformed),
    ("GET / HTTP/1.1\r\nContent-Length: x\r\n\r\n", .malformed),
])
func requestsAreParsed(text: String, expected: HTTPRequest.Parsed) {
    #expect(HTTPRequest.parse(Data(text.utf8)) == expected)
}

@Test(arguments: [(x: 0, width: 1240, expected: 1316), (2000, 500, 56), (0, 2600, 0)])
func rearAreaIsMeasuredFromTheOtherEdge(x: Int, width: Int, expected: Int) {
    let area = ScanArea(x: x, y: 5, width: width, height: 9).mirrored(sheetWidth: 2556)
    #expect(area == ScanArea(x: expected, y: 5, width: width, height: 9))
}
