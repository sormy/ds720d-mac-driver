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

private let window = ScanWindow(lineResolution: .standard, isDuplex: false)

private func capturedLines(
    _ fake: FakeScanner, timeout: TimeInterval = DocumentScanner.scanTimeout, maxStrips: Int = .max
) throws -> Int {
    var strips: [RawStrip] = []
    try scanner(fake).scan(window, timeout: timeout) { strip in
        strips.append(strip)
        return strips.count < maxStrips
    }
    #expect(fake.commands.last?.first == 0x17)
    return strips.map(\.samples.count).reduce(0, +) / RawStrip.bytesPerLine
}

@Test func endlessScanStopsAtTheMaximumLength() throws {
    #expect(try capturedLines(FakeScanner()) == 32 * 300)
}

@Test func slowScanStopsAtTheTimeout() throws {
    #expect(try capturedLines(FakeScanner(), timeout: 0) == 0)
}

@Test func cancelledScanStops() throws {
    #expect(try capturedLines(FakeScanner(), maxStrips: 2) == 2 * StripAssembler.linesPerStrip)
}

@Test func interruptedScanKeepsTheCapturedPart() throws {
    let fake = FakeScanner()
    fake.imageBlocksBeforeFailure = 1
    #expect(try capturedLines(fake) == 800)
}

@Test func scanThatCapturedNothingFails() {
    let fake = FakeScanner()
    fake.imageBlocksBeforeFailure = 0
    #expect(throws: ScannerChannel.Failure.self) { try scanner(fake).scan(window) { _ in true } }
}
