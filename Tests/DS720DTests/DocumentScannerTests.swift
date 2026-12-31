import Foundation
import Testing

@testable import DS720D

/// Emulates the scanner behind the vendor tunnel.
private final class FakeScanner: SCSITransport {
    var signature = Data("NOVA".utf8)
    var responses: [UInt8: [UInt8]] = [:]
    var failingOpcodes: Set<UInt8> = []
    var busyPolls = 0
    var imageBlocksBeforeFailure = Int.max
    private(set) var commands: [[UInt8]] = []
    private(set) var locked = false

    func perform(_ request: SCSIRequest) throws -> Data {
        #expect(VendorRequest.isAllowed(request))
        if request.commandBlock[0] == 0xC3, case .receive(let length) = request.transfer {
            return Data(count: length)
        }
        let stage = (request.commandBlock[10], request.commandBlock[11], request.commandBlock[12])
        switch (request.transfer, stage) {
        case (.send(let command), (2, 3, 0)):
            #expect(locked)
            commands.append([UInt8](command))
            return Data()
        case (.receive(let length), (2, 1, _)):
            return Data(count: length)
        case (.receive(let length), (2, 2, 0)):
            #expect(locked)
            return Data((responses[commands.last![0]] ?? []).prefix(length))
        case (.receive, (2, 2, 2)):
            if imageBlocksBeforeFailure == 0 { failingOpcodes.insert(0x28) }
            imageBlocksBeforeFailure -= 1
            return endlessImageReply
        case (.receive, (2, 2, 1)):
            return Data([failingOpcodes.contains(commands.last![0]) ? 2 : 0, 0, 0, 0])
        case (.receive, (0xFF, 2, _)):
            return signature
        case (.receive, (0xFF, let session, _)):
            return sessionReply(session)
        default:
            Issue.record("Unexpected request \(request)")
            return Data()
        }
    }

    /// Always announces another block of 2592 × 2400 bytes.
    private var endlessImageReply: Data {
        Data([1, 0, 0, 0]) + Data(count: 8) + Data([0x20, 0x0A, 0, 0, 0x60, 0x09, 0, 0]) + Data(count: 4)
    }

    private func sessionReply(_ session: UInt8) -> Data {
        var acknowledged = true
        switch session {
        case 4 where busyPolls > 0:
            busyPolls -= 1
            acknowledged = false
        case 5: locked = true
        case 6: locked = false
        default: break
        }
        return Data([16, 0, 0, 0, 0, 0, 0, 0, acknowledged ? 1 : 0, 0, 0, 0, 0, 0, 0, 0])
    }
}

private func scanner(_ fake: FakeScanner) throws -> DocumentScanner {
    DocumentScanner(channel: try ScannerChannel(transport: fake))
}

private let inquiry: [UInt8] =
    [6, 0, 2, 2, 31, 0, 0, 0] + Array("Brother DS-720D         1.00".utf8)

@Test func identifyReadsHeaderThenFullInquiry() throws {
    let fake = FakeScanner()
    fake.responses[0x12] = inquiry
    let identity = try scanner(fake).identify()
    #expect(identity.vendor == "Brother")
    #expect(identity.product == "DS-720D")
    #expect(identity.revision == "1.00")
    #expect(fake.commands == [[0x12, 0, 0, 0, 5, 0, 0, 0, 0, 0], [0x12, 0, 0, 0, 36, 0, 0, 0, 0, 0]])
    #expect(!fake.locked)
}

@Test func truncatedInquiryIsRejected() {
    let fake = FakeScanner()
    fake.responses[0x12] = [0, 0]
    #expect(throws: DocumentScanner.Failure.shortResponse(Data([0, 0]))) { try scanner(fake).identify() }
}

@Test(arguments: [(UInt8(0x00), PaperState.absent), (0x01, .present), (0x80, .absent), (0x81, .present)])
func paperPresenceUsesLowestBit(status: UInt8, expected: PaperState) throws {
    let fake = FakeScanner()
    fake.responses[0x08] = [status, 0]
    fake.busyPolls = 2
    #expect(try scanner(fake).paperState() == expected)
}

@Test func scannerErrorIsReportedWithSense() throws {
    let fake = FakeScanner()
    let sense: [UInt8] = [0x70, 0, 2, 0, 0, 0, 0, 14, 0, 0, 0, 0, 0x3A, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    fake.responses[0x03] = sense
    fake.failingOpcodes = [0x08]
    let expected = try #require(SenseData(Data(sense)))
    #expect(throws: ScannerChannel.Failure.commandFailed(opcode: 0x08, expected)) {
        try scanner(fake).paperState()
    }
    #expect(!fake.locked)
}

@Test func foreignDeviceIsRejected() {
    let fake = FakeScanner()
    fake.signature = Data("DISK".utf8)
    #expect(throws: ScannerChannel.Failure.unexpectedSignature(fake.signature)) { try scanner(fake) }
}

@Test(arguments: [(UInt8(1), PaperState.jammed), (2, .coverOpen), (3, .absent)])
func feederFaultsAreRecognized(qualifier: UInt8, expected: PaperState) throws {
    let fake = FakeScanner()
    fake.responses[0x03] =
        [0x70, 0, 15, 0, 0, 0, 0, 14, 0, 0, 0, 0, 0x80, qualifier] + Array(repeating: 0, count: 8)
    fake.failingOpcodes = [0x08]
    #expect(try scanner(fake).paperState() == expected)
}

@Test func endlessScanStopsAtTheMaximumLength() throws {
    let fake = FakeScanner()
    let pages = try scanner(fake).scan(ScanWindow(lineResolution: .standard, isDuplex: false))
    #expect(pages.map(\.samples.count) == [32 * 300 * 2592 * 3])
    #expect(fake.commands.last?.first == 0x17)
}

@Test func slowScanStopsAtTheTimeout() throws {
    let fake = FakeScanner()
    let pages = try scanner(fake).scan(ScanWindow(lineResolution: .standard, isDuplex: false), timeout: 0)
    #expect(pages.map(\.samples.count) == [0])
    #expect(fake.commands.last?.first == 0x17)
}

@Test func interruptedScanKeepsTheCapturedPart() throws {
    let fake = FakeScanner()
    fake.imageBlocksBeforeFailure = 1
    let pages = try scanner(fake).scan(ScanWindow(lineResolution: .standard, isDuplex: false))
    #expect(pages.map(\.samples.count) == [2592 * 2400])
    #expect(fake.commands.last?.first == 0x17)
}

@Test func scanThatCapturedNothingFails() {
    let fake = FakeScanner()
    fake.imageBlocksBeforeFailure = 0
    #expect(throws: ScannerChannel.Failure.self) {
        try scanner(fake).scan(ScanWindow(lineResolution: .standard, isDuplex: false))
    }
}
