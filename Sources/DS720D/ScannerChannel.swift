import Foundation

struct ScannerCommand: Equatable {
    let bytes: [UInt8]
    let responseLength: Int

    var opcode: UInt8 { bytes[0] }

    init(_ bytes: [UInt8], responseLength: Int = 0) {
        self.bytes = bytes
        self.responseLength = responseLength
    }

    private init(_ opcode: UInt8, responseLength: UInt8) {
        self.init([opcode, 0, 0, 0, responseLength, 0, 0, 0, 0, 0], responseLength: Int(responseLength))
    }

    static let requestSense = ScannerCommand(0x03, responseLength: UInt8(SenseData.length))
    static let mediaCheck = ScannerCommand(0x08, responseLength: 2)

    static func inquiry(responseLength: UInt8) -> ScannerCommand {
        ScannerCommand(0x12, responseLength: responseLength)
    }
}

/// Sends scanner commands through `VendorRequest` tunnelling.
public final class ScannerChannel {
    public enum Failure: Error, Equatable {
        case unexpectedSignature(Data)
        case malformedSessionReply(Data)
        case timedOut
        case commandFailed(opcode: UInt8, SenseData)
        case requestSenseFailed
        case imageTransferFailed(status: UInt32)
    }

    private static let signature: UInt32 = 0x4156_4F4E
    private static let statusLength = 4
    /// The scanner stops feeding when its image blocks are collected late.
    private static let pollInterval: TimeInterval = 0.002
    private static let maxPolls = 5000
    private static let imageTimeout: TimeInterval = 15

    private let transport: any SCSITransport

    public init(transport: any SCSITransport) throws {
        self.transport = transport
        let reply = try transport.perform(VendorRequest.session(.signature).scsiRequest)
        guard reply.littleEndianUInt32(at: 0) == Self.signature else {
            throw Failure.unexpectedSignature(reply)
        }
        // A client that died mid-command leaves the scanner locked.
        _ = try isAcknowledged(.unlock)
    }

    @discardableResult
    func perform(_ command: ScannerCommand) throws -> Data {
        let (response, succeeded) = try execute(command)
        guard succeeded else { throw try failure(of: command) }
        return response
    }

    /// Returns nil at the end of the page.
    func readImageBlock(_ command: ScannerCommand) throws -> Data? {
        try locked { try perform(.write(Data(command.bytes))) }
        let transfer = try waitForImage()
        let data = transfer.length > 0 ? try readMemory(transfer) : nil
        guard try isStatusClear() else { throw try failure(of: command) }
        switch transfer.status {
        case ImageTransfer.ready, ImageTransfer.endOfPage: return data
        default: throw Failure.imageTransferFailed(status: transfer.status)
        }
    }

    private func waitForImage() throws -> ImageTransfer {
        let deadline = Date(timeIntervalSinceNow: Self.imageTimeout)
        while Date() < deadline {
            let transfer = ImageTransfer(try readMailbox(.imageTransfer, length: ImageTransfer.replyLength))
            if transfer.status != ImageTransfer.pending { return transfer }
            Thread.sleep(forTimeInterval: Self.pollInterval)
        }
        throw Failure.timedOut
    }

    private func readMemory(_ transfer: ImageTransfer) throws -> Data {
        var data = Data(capacity: transfer.length)
        while data.count < transfer.length {
            let length = min(transfer.length - data.count, SCSIRequest.maxTransferLength)
            data += try perform(.readMemory(address: transfer.address + UInt32(data.count), length: length))
        }
        return data
    }

    private func failure(of command: ScannerCommand) throws -> Failure {
        let (senseBytes, senseSucceeded) = try execute(.requestSense)
        guard senseSucceeded, let sense = SenseData(senseBytes) else { throw Failure.requestSenseFailed }
        return Failure.commandFailed(opcode: command.opcode, sense)
    }

    private func execute(_ command: ScannerCommand) throws -> (response: Data, succeeded: Bool) {
        try locked { try perform(.write(Data(command.bytes))) }
        let response =
            command.responseLength > 0 ? try readMailbox(.scanner, length: command.responseLength) : Data()
        return (response, try isStatusClear())
    }

    private func isStatusClear() throws -> Bool {
        try readMailbox(.status, length: Self.statusLength).allSatisfy { $0 == 0 }
    }

    private func readMailbox(_ mailbox: VendorRequest.Mailbox, length: Int) throws -> Data {
        try locked {
            try perform(.prepareRead(mailbox, length: length))
            try poll(.isFinished)
            return try perform(.read(mailbox, length: length))
        }
    }

    @discardableResult
    private func locked(_ body: () throws -> Data) throws -> Data {
        try poll(.lock)
        defer { _ = try? isAcknowledged(.unlock) }
        let result = try body()
        try poll(.isFinished)
        return result
    }

    private func poll(_ session: VendorRequest.Session) throws {
        for _ in 0..<Self.maxPolls {
            if try isAcknowledged(session) { return }
            Thread.sleep(forTimeInterval: Self.pollInterval)
        }
        throw Failure.timedOut
    }

    private func isAcknowledged(_ session: VendorRequest.Session) throws -> Bool {
        let reply = try perform(.session(session))
        guard reply.count == VendorRequest.sessionReplyLength,
            reply.littleEndianUInt32(at: 0) == UInt32(VendorRequest.sessionReplyLength)
        else { throw Failure.malformedSessionReply(reply) }
        return reply.littleEndianUInt32(at: 8) != 0
    }

    @discardableResult
    private func perform(_ request: VendorRequest) throws -> Data {
        try transport.perform(request.scsiRequest)
    }
}

private struct ImageTransfer {
    static let replyLength = 24
    static let pending: UInt32 = 0
    static let ready: UInt32 = 1
    static let endOfPage: UInt32 = 3

    let status: UInt32
    let length: Int
    let address: UInt32

    init(_ reply: Data) {
        status = reply.littleEndianUInt32(at: 0)
        length = Int(reply.littleEndianUInt32(at: 12)) * Int(reply.littleEndianUInt32(at: 16))
        address = reply.littleEndianUInt32(at: 20)
    }
}
