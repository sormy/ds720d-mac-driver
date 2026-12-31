import Foundation
import Testing

@testable import DS720D

private final class ScriptedPipes: BulkPipes {
    enum Reply {
        case data([UInt8])
        case status(UInt8)
        case staleStatus
        case stall
    }

    private var replies: [Reply]
    private(set) var sent: [Data] = []
    private(set) var clearedStalls = 0

    init(_ replies: [Reply]) { self.replies = replies }

    func send(_ data: Data) { sent.append(data) }

    func receive(upTo length: Int) throws -> Data {
        switch replies.removeFirst() {
        case .data(let bytes): return Data(bytes.prefix(length))
        case .status(let status):
            return statusWrapper(tag: [UInt8](sent.last { $0.count == 31 }![4..<8]), status)
        case .staleStatus: return statusWrapper(tag: [0xFF, 0xFF, 0xFF, 0xFF], 0)
        case .stall: throw BulkPipeError.stalled
        }
    }

    func clearReceiveStall() { clearedStalls += 1 }

    private func statusWrapper(tag: [UInt8], _ status: UInt8) -> Data {
        Data([0x55, 0x53, 0x42, 0x53] + tag + [0, 0, 0, 0, status])
    }
}

private func sense(key: UInt8, code: UInt8 = 0) -> [UInt8] {
    [0x70, 0, key, 0, 0, 0, 0, 14, 0, 0, 0, 0, code, 0, 0, 0, 0, 0, 0, 0, 0, 0]
}

private let readTwoBytes = SCSIRequest(commandBlock: [0xAB], transfer: .receive(2))

private func perform(_ request: SCSIRequest, _ pipes: ScriptedPipes) throws -> Data {
    try BulkOnlyTransport(pipes: pipes).perform(request)
}

@Test(
    arguments: [
        (readTwoBytes, 0x80, []),
        (SCSIRequest(commandBlock: [0xAB], transfer: .send(Data([7, 8]))), 0x00, [Data([7, 8])]),
    ] as [(SCSIRequest, UInt8, [Data])])
func wrapperMatchesBulkOnlyLayout(request: SCSIRequest, direction: UInt8, payload: [Data]) throws {
    let pipes = ScriptedPipes(payload.isEmpty ? [.data([1, 2]), .status(0)] : [.status(0)])
    #expect(try perform(request, pipes) == (payload.isEmpty ? Data([1, 2]) : Data()))
    let wrapper: [UInt8] =
        [0x55, 0x53, 0x42, 0x43, 1, 0, 0, 0, 2, 0, 0, 0, direction, 0, 16, 0xAB]
        + [UInt8](repeating: 0, count: 15)
    #expect(pipes.sent == [Data(wrapper)] + payload)
}

@Test func unitAttentionIsRetried() throws {
    let pipes = ScriptedPipes([
        .stall, .status(1), .data(sense(key: 6)), .status(0), .data([1, 0]), .status(0),
    ])
    #expect(try perform(readTwoBytes, pipes) == Data([1, 0]))
    #expect(pipes.clearedStalls == 1)
}

@Test func otherSenseIsReportedWithoutRetry() throws {
    let bytes = sense(key: 5, code: 0x20)
    let expected = try #require(SenseData(Data(bytes)))
    #expect(throws: BulkOnlyTransport.Failure.commandFailed(opcode: 0xAB, expected)) {
        try perform(readTwoBytes, ScriptedPipes([.stall, .status(1), .data(bytes), .status(0)]))
    }
}

@Test func stalledStatusIsReadAgain() throws {
    #expect(try perform(readTwoBytes, ScriptedPipes([.data([1, 0]), .stall, .status(0)])) == Data([1, 0]))
}

@Test func statusForAnotherCommandIsRejected() {
    #expect(throws: BulkOnlyTransport.Failure.self) {
        try perform(readTwoBytes, ScriptedPipes([.data([1, 0]), .staleStatus]))
    }
}

@Test func phaseErrorIsReported() {
    #expect(throws: BulkOnlyTransport.Failure.phaseError) {
        try perform(readTwoBytes, ScriptedPipes([.data([1, 0]), .status(2)]))
    }
}
