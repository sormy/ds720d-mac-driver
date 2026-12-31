import Foundation

public struct ScannerIdentity: Equatable, Sendable {
    private static let standardLength = 36

    public let vendor: String
    public let product: String
    public let revision: String
    public let rawInquiry: Data

    init?(inquiry: Data) {
        guard inquiry.count >= Self.standardLength else { return nil }
        let bytes = [UInt8](inquiry)
        func text(_ range: Range<Int>) -> String {
            String(decoding: bytes[range], as: UTF8.self).trimmingCharacters(in: .whitespaces)
        }
        vendor = text(8..<16)
        product = text(16..<32)
        revision = text(32..<36)
        rawInquiry = inquiry
    }
}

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

    private static let inquiryHeaderLength: UInt8 = 5
    private static let paperPresentBit: UInt8 = 0x01
    /// Far more than the longest sheet takes.
    public static let scanTimeout: TimeInterval = 120

    private let channel: ScannerChannel

    public init(channel: ScannerChannel) {
        self.channel = channel
    }

    public func identify() throws -> ScannerIdentity {
        let header = try channel.perform(.inquiry(responseLength: Self.inquiryHeaderLength))
        guard header.count == Int(Self.inquiryHeaderLength), let additionalLength = header.last else {
            throw Failure.shortResponse(header)
        }
        let fullLength = UInt8(clamping: Int(Self.inquiryHeaderLength) + Int(additionalLength))
        let inquiry = try channel.perform(.inquiry(responseLength: fullLength))
        guard let identity = ScannerIdentity(inquiry: inquiry) else { throw Failure.shortResponse(inquiry) }
        return identity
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

    /// Feeds one sheet and returns its sides, front first. An interrupted scan returns the part it captured.
    public func scan(_ window: ScanWindow, timeout: TimeInterval = scanTimeout) throws -> [RawPage] {
        for command in ScannerCommand.prepareScan(window) { try channel.perform(command) }
        defer { _ = try? channel.perform(.release) }
        try channel.perform(.startScan)

        let deadline = Date(timeIntervalSinceNow: timeout)
        var blocks: [Data] = []
        var byteCount = 0
        do {
            while byteCount < window.maxByteCount, Date() < deadline,
                let block = try channel.readImageBlock(.readImage)
            {
                blocks.append(block)
                byteCount += block.count
            }
        } catch {
            if blocks.isEmpty { throw error }
        }
        return window.pages(from: blocks)
    }
}
