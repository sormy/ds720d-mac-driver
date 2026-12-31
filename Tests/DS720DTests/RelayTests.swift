import Foundation
import Testing

@testable import DS720D

private final class RecordingTransport: SCSITransport, @unchecked Sendable {
    private(set) var requests: [SCSIRequest] = []

    func perform(_ request: SCSIRequest) -> Data {
        requests.append(request)
        guard case .receive(let length) = request.transfer else { return Data() }
        return Data(repeating: 0x5A, count: length)
    }
}

private func withRelay(_ transport: RecordingTransport, _ body: (RelayClient) throws -> Void) throws {
    let requests = Pipe()
    let replies = Pipe()
    let serverFinished = DispatchSemaphore(value: 0)
    // Both ends block while they wait, and small machines run out of shared threads.
    Thread.detachNewThread {
        #expect(throws: Never.self) {
            try RelayServer(
                transport: transport, input: requests.fileHandleForReading,
                output: replies.fileHandleForWriting
            ).run()
        }
        serverFinished.signal()
    }
    defer { serverFinished.wait() }
    defer { try? requests.fileHandleForWriting.close() }
    try body(RelayClient(input: replies.fileHandleForReading, output: requests.fileHandleForWriting))
}

@Test func relayCarriesDataBothWays() throws {
    let transport = RecordingTransport()
    let write = VendorRequest.write(Data([1, 2, 3])).scsiRequest
    let read = VendorRequest.read(.scanner, length: SCSIRequest.maxTransferLength).scsiRequest
    try withRelay(transport) { client in
        let written = try client.perform(write)
        let received = try client.perform(read)
        #expect(written.isEmpty)
        #expect(received == Data(repeating: 0x5A, count: SCSIRequest.maxTransferLength))
    }
    #expect(transport.requests == [write, read])
}

@Test func memoryReadMatchesVendorLayout() {
    let request = VendorRequest.readMemory(address: 0x0123_4567, length: 0x10000).scsiRequest
    let block: [UInt8] = [0xC3, 0x07, 0x01, 0x23, 0x45, 0x67, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0]
    #expect(request == SCSIRequest(commandBlock: block, transfer: .receive(0x10000)))
    #expect(VendorRequest.isAllowed(request))
}

private func vendorBlock(group: UInt8, stage: UInt8, mailbox: UInt8) -> [UInt8] {
    [0xC5, 0x07, 0, 0, 0, 0, 0, 0, 0, 4, group, stage, mailbox]
}

@Test(arguments: [
    SCSIRequest(commandBlock: vendorBlock(group: 2, stage: 3, mailbox: 4), transfer: .send(Data(count: 4))),
    SCSIRequest(commandBlock: vendorBlock(group: 2, stage: 3, mailbox: 5), transfer: .send(Data(count: 4))),
    SCSIRequest(commandBlock: vendorBlock(group: 2, stage: 3, mailbox: 6), transfer: .send(Data(count: 4))),
    SCSIRequest(commandBlock: vendorBlock(group: 0, stage: 0, mailbox: 0), transfer: .send(Data(count: 4))),
    SCSIRequest(commandBlock: [0x2A], transfer: .send(Data(count: 4))),
    SCSIRequest(commandBlock: [0xC3, 0x07, 0, 0, 0, 0, 0, 0, 0, 4], transfer: .send(Data(count: 4))),
    SCSIRequest(commandBlock: [0xC4, 0x07, 0, 0, 0, 0, 0, 0, 0, 4], transfer: .send(Data(count: 4))),
])
func relayRefusesFirmwareAndUnknownRequests(request: SCSIRequest) throws {
    let transport = RecordingTransport()
    try withRelay(transport) { client in
        #expect(throws: RelayClient.Failure.rejected("requestNotAllowed")) {
            try client.perform(request)
        }
    }
    #expect(transport.requests.isEmpty)
}
