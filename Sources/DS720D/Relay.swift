import Foundation

/// Wire format between the root relay and its unprivileged client.
///
/// Request: command block, direction, length, payload when sending.
/// Reply: outcome, length, payload (device data or an error description).
private enum RelayFormat {
    static let lengthSize = 4
    static let requestHeaderLength = SCSIRequest.commandBlockLength + 1 + lengthSize
    static let replyHeaderLength = 1 + lengthSize

    enum Direction: UInt8 { case receive, send }
    enum Outcome: UInt8 { case success, failure }

    static func frame(_ prefix: Data, _ length: Int, _ payload: Data) -> Data {
        var frame = prefix
        frame.append(littleEndian: UInt32(length))
        return frame + payload
    }
}

extension FileHandle {
    /// Returns nil when the other side closed the stream.
    fileprivate func readExactly(_ count: Int) throws -> Data? {
        var data = Data()
        while data.count < count {
            guard let chunk = try read(upToCount: count - data.count), !chunk.isEmpty else { return nil }
            data.append(chunk)
        }
        return data
    }
}

public struct RelayServer {
    public enum Failure: Error, Equatable {
        case malformedRequest
        case requestNotAllowed
    }

    private let transport: any SCSITransport
    private let input: FileHandle
    private let output: FileHandle

    public init(transport: any SCSITransport, input: FileHandle, output: FileHandle) {
        self.transport = transport
        self.input = input
        self.output = output
    }

    /// Serves requests until the client closes its end.
    public func run() throws {
        while let request = try readRequest() {
            do {
                guard VendorRequest.isAllowed(request) else { throw Failure.requestNotAllowed }
                try reply(.success, transport.perform(request))
            } catch {
                try reply(.failure, Data(String(describing: error).utf8))
            }
        }
    }

    private func readRequest() throws -> SCSIRequest? {
        guard let header = try input.readExactly(RelayFormat.requestHeaderLength) else { return nil }
        let commandBlock = [UInt8](header.prefix(SCSIRequest.commandBlockLength))
        let length = Int(header.littleEndianUInt32(at: SCSIRequest.commandBlockLength + 1))
        guard let direction = RelayFormat.Direction(rawValue: header[SCSIRequest.commandBlockLength]),
            length <= SCSIRequest.maxTransferLength
        else { throw Failure.malformedRequest }
        switch direction {
        case .receive:
            return SCSIRequest(commandBlock: commandBlock, transfer: .receive(length))
        case .send:
            guard let payload = try input.readExactly(length) else { return nil }
            return SCSIRequest(commandBlock: commandBlock, transfer: .send(payload))
        }
    }

    private func reply(_ outcome: RelayFormat.Outcome, _ payload: Data) throws {
        try output.write(
            contentsOf: RelayFormat.frame(Data([outcome.rawValue]), payload.count, payload))
    }
}

public struct RelayClient: SCSITransport {
    public enum Failure: Error, Equatable {
        case disconnected
        case rejected(String)
    }

    private let input: FileHandle
    private let output: FileHandle

    public init(input: FileHandle, output: FileHandle) {
        self.input = input
        self.output = output
    }

    public func perform(_ request: SCSIRequest) throws -> Data {
        try output.write(contentsOf: Self.encode(request))
        guard let header = try input.readExactly(RelayFormat.replyHeaderLength),
            let payload = try input.readExactly(Int(header.littleEndianUInt32(at: 1)))
        else { throw Failure.disconnected }
        guard header[0] == RelayFormat.Outcome.success.rawValue else {
            throw Failure.rejected(String(decoding: payload, as: UTF8.self))
        }
        return payload
    }

    private static func encode(_ request: SCSIRequest) -> Data {
        switch request.transfer {
        case .receive(let length):
            frame(request, .receive, length, Data())
        case .send(let data):
            frame(request, .send, data.count, data)
        }
    }

    private static func frame(
        _ request: SCSIRequest, _ direction: RelayFormat.Direction, _ length: Int, _ payload: Data
    ) -> Data {
        RelayFormat.frame(request.commandBlock + [direction.rawValue], length, payload)
    }
}
