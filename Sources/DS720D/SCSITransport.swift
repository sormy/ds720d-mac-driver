import Foundation

public protocol SCSITransport {
    /// Returns the data read from the device, or empty data for `.send`.
    func perform(_ request: SCSIRequest) throws -> Data
}

public struct SCSIRequest: Equatable, Sendable {
    public enum Transfer: Equatable, Sendable {
        case receive(Int)
        case send(Data)
    }

    public static let commandBlockLength = 16
    /// Limit enforced by the vendor driver for a single transfer.
    public static let maxTransferLength = 0x10000

    public let commandBlock: Data
    public let transfer: Transfer

    public init(commandBlock: [UInt8], transfer: Transfer) {
        precondition(commandBlock.count <= Self.commandBlockLength)
        self.commandBlock =
            Data(commandBlock) + Data(count: Self.commandBlockLength - commandBlock.count)
        self.transfer = transfer
    }

    var opcode: UInt8 { commandBlock[0] }

    static let requestSense = SCSIRequest(
        commandBlock: [0x03, 0, 0, 0, UInt8(SenseData.length)], transfer: .receive(SenseData.length))
}

public struct SenseData: Equatable, Sendable {
    static let length = 22
    private static let minimumLength = 14
    private static let unitAttentionKey: UInt8 = 0x06

    public let key: UInt8
    public let code: UInt8
    public let qualifier: UInt8

    init?(_ data: Data) {
        guard data.count >= Self.minimumLength else { return nil }
        let bytes = [UInt8](data)
        key = bytes[2] & 0x0F
        code = bytes[12]
        qualifier = bytes[13]
    }

    var isUnitAttention: Bool { key == Self.unitAttentionKey }
}
