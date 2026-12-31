import Foundation

public enum PaperState: Equatable, Sendable {
    case absent
    case present
    case jammed
    case coverOpen

    private static let feederSenseCode: UInt8 = 0x80

    fileprivate init?(_ sense: SenseData) {
        guard sense.code == Self.feederSenseCode else { return nil }
        switch sense.qualifier {
        case 1: self = .jammed
        case 2: self = .coverOpen
        case 3: self = .absent
        default: return nil
        }
    }
}

public struct DocumentScanner {
    public enum Failure: Error, Equatable {
        case shortResponse(Data)
    }

    private static let paperPresentBit: UInt8 = 0x01
    /// Far more than the longest sheet takes.
    public static let scanTimeout: TimeInterval = 120

    private let channel: ScannerChannel

    public init(channel: ScannerChannel) {
        self.channel = channel
    }

    public func paperState() throws -> PaperState {
        let response: Data
        do {
            response = try channel.perform(.mediaCheck)
        } catch ScannerChannel.Failure.commandFailed(let opcode, let sense) {
            guard let state = PaperState(sense) else {
                throw ScannerChannel.Failure.commandFailed(opcode: opcode, sense)
            }
            return state
        }
        guard let status = response.first else { throw Failure.shortResponse(response) }
        return status & Self.paperPresentBit != 0 ? .present : .absent
    }

    /// Feeds one sheet and passes on its strips as they arrive, until `onStrip` returns false.
    /// An interrupted scan keeps the part it captured.
    public func scan(
        _ window: ScanWindow, timeout: TimeInterval = scanTimeout, onStrip: (RawStrip) throws -> Bool
    ) throws {
        for command in ScannerCommand.prepareScan(window) { try channel.perform(command) }
        defer { _ = try? channel.perform(.release) }
        try channel.perform(.startScan)

        let deadline = Date(timeIntervalSinceNow: timeout)
        var assembler = StripAssembler(isDuplex: window.isDuplex)
        var byteCount = 0
        while byteCount < window.maxByteCount, Date() < deadline,
            let block = try nextBlock(isFirst: byteCount == 0)
        {
            byteCount += block.count
            for strip in assembler.append(block) where try !onStrip(strip) { return }
        }
        if let rest = assembler.finish() { _ = try onStrip(rest) }
    }

    private func nextBlock(isFirst: Bool) throws -> Data? {
        do {
            return try channel.readImageBlock(.readImage)
        } catch {
            if isFirst { throw error }
            return nil
        }
    }
}
