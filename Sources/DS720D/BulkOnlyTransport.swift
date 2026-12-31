import Foundation

/// USB Mass Storage Bulk-Only Transport.
public final class BulkOnlyTransport: SCSITransport {
    public enum Failure: Error, Equatable {
        case malformedStatus(Data)
        case phaseError
        case commandFailed(opcode: UInt8, SenseData)
        case requestSenseFailed
    }

    private enum CommandStatus: UInt8 {
        case passed, failed, phaseError
    }

    private static let commandSignature: UInt32 = 0x4342_5355
    private static let statusSignature: UInt32 = 0x5342_5355
    private static let statusLength = 13
    private static let deviceToHost: UInt8 = 0x80
    private static let hostToDevice: UInt8 = 0
    private static let logicalUnit: UInt8 = 0
    private static let maxAttempts = 3

    private let pipes: any BulkPipes
    private var tag: UInt32 = 0

    public init(pipes: any BulkPipes) {
        self.pipes = pipes
    }

    public func perform(_ request: SCSIRequest) throws -> Data {
        var lastSense: SenseData?
        for _ in 0..<Self.maxAttempts {
            let (data, status) = try execute(request)
            if status == .passed { return data }
            let sense = try requestSense()
            lastSense = sense
            // Reported once after every USB reset; the retry is expected to succeed.
            guard sense.isUnitAttention else { break }
        }
        guard let lastSense else { throw Failure.requestSenseFailed }
        throw Failure.commandFailed(opcode: request.opcode, lastSense)
    }

    private func requestSense() throws -> SenseData {
        let (data, status) = try execute(.requestSense)
        guard status == .passed, let sense = SenseData(data) else { throw Failure.requestSenseFailed }
        return sense
    }

    private func execute(_ request: SCSIRequest) throws -> (Data, CommandStatus) {
        tag &+= 1
        try pipes.send(commandWrapper(for: request))
        var received = Data()
        switch request.transfer {
        case .receive(0): break
        case .receive(let length): received = try receiveData(upTo: length)
        case .send(let data): try pipes.send(data)
        }
        return (received, try receiveStatus())
    }

    private func commandWrapper(for request: SCSIRequest) -> Data {
        let (length, direction) =
            switch request.transfer {
            case .receive(let length): (length, Self.deviceToHost)
            case .send(let data): (data.count, Self.hostToDevice)
            }
        var wrapper = Data()
        wrapper.append(littleEndian: Self.commandSignature)
        wrapper.append(littleEndian: tag)
        wrapper.append(littleEndian: UInt32(length))
        wrapper.append(contentsOf: [direction, Self.logicalUnit, UInt8(SCSIRequest.commandBlockLength)])
        wrapper.append(request.commandBlock)
        return wrapper
    }

    private func receiveData(upTo length: Int) throws -> Data {
        do {
            return try pipes.receive(upTo: length)
        } catch BulkPipeError.stalled {
            try pipes.clearReceiveStall()
            return Data()
        }
    }

    private func receiveStatus() throws -> CommandStatus {
        let wrapper: Data
        do {
            wrapper = try pipes.receive(upTo: Self.statusLength)
        } catch BulkPipeError.stalled {
            try pipes.clearReceiveStall()
            wrapper = try pipes.receive(upTo: Self.statusLength)
        }
        guard wrapper.count == Self.statusLength,
            wrapper.littleEndianUInt32(at: 0) == Self.statusSignature,
            wrapper.littleEndianUInt32(at: 4) == tag,
            let status = CommandStatus(rawValue: wrapper[wrapper.startIndex + 12])
        else { throw Failure.malformedStatus(wrapper) }
        guard status != .phaseError else { throw Failure.phaseError }
        return status
    }
}
