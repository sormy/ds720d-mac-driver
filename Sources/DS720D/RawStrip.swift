import Foundation

public enum Side: CaseIterable, Sendable {
    case front
    case rear

    /// What each sensor reports for white paper, per channel.
    public var whiteLevels: [UInt8] {
        switch self {
        case .front: [200, 198, 189]
        case .rear: [185, 183, 176]
        }
    }
}

/// Consecutive lines of one side. Every line holds all red samples, then all green, then all blue.
public struct RawStrip: Equatable, Sendable {
    public static let channelCount = 3
    public static let pixelsPerLine = 2592
    public static let bytesPerLine = pixelsPerLine * channelCount
    /// The rest of each line is padding.
    public static let sensorPixels = 2556

    public let side: Side
    public let samples: Data

    public init(side: Side, samples: Data) {
        self.side = side
        self.samples = samples
    }

    /// The rear sensor reads each line from right to left.
    func mirrored() -> RawStrip {
        var samples = Data(samples)
        samples.withUnsafeMutableBytes { bytes in
            for start in stride(from: 0, to: bytes.count, by: Self.pixelsPerLine) {
                bytes[start..<start + Self.sensorPixels].reverse()
            }
        }
        return RawStrip(side: side, samples: samples)
    }
}

/// Splits the scanner's data into strips. A two-sided scan alternates between the sides after every strip.
struct StripAssembler {
    static let linesPerStrip = 80
    private static let stripLength = linesPerStrip * RawStrip.bytesPerLine

    let isDuplex: Bool
    private var pending = Data()
    private var side = Side.front

    init(isDuplex: Bool) {
        self.isDuplex = isDuplex
    }

    mutating func append(_ block: Data) -> [RawStrip] {
        pending += block
        var strips: [RawStrip] = []
        while pending.count >= Self.stripLength { strips.append(takeStrip(ofLength: Self.stripLength)) }
        return strips
    }

    /// The incomplete strip at the end of a page.
    mutating func finish() -> RawStrip? {
        let length = pending.count / RawStrip.bytesPerLine * RawStrip.bytesPerLine
        return length > 0 ? takeStrip(ofLength: length) : nil
    }

    private mutating func takeStrip(ofLength length: Int) -> RawStrip {
        let strip = RawStrip(side: side, samples: Data(pending.prefix(length)))
        pending = Data(pending.dropFirst(length))
        defer { if isDuplex { side = side == .front ? .rear : .front } }
        return side == .rear ? strip.mirrored() : strip
    }
}
