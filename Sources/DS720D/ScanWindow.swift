import Foundation

/// The scanner always captures full-width color; everything else is derived from that.
public struct ScanWindow: Equatable, Sendable {
    public enum LineResolution: Int, CaseIterable, Sendable {
        case standard = 300
        case fine = 600
    }

    /// The longest sheets the scanner accepts. Scanning ends with the sheet, so every scan allows this length.
    public static let maxLengthInInches = 32
    public static let maxDuplexLengthInInches = 16

    public static let pixelResolution = 300
    static let pixelsPerLine = 2592
    static let bytesPerLine = pixelsPerLine * RawPage.channelCount
    /// The rest of each line is padding.
    public static let sensorPixels = 2556
    private static let baseUnitsPerInch = 1200
    private static let frontWhiteLevels: [UInt8] = [200, 198, 189]
    private static let rearWhiteLevels: [UInt8] = [185, 183, 176]
    private static let duplexExtraLines = 8
    /// The scanner alternates between the sides after this many lines.
    private static let duplexBlockLines = 80

    public let lineResolution: LineResolution
    public let isDuplex: Bool
    private var lengthInInches: Int { isDuplex ? Self.maxDuplexLengthInInches : Self.maxLengthInInches }

    public init(lineResolution: LineResolution, isDuplex: Bool) {
        self.lineResolution = lineResolution
        self.isDuplex = isDuplex
    }

    private var lineCount: Int {
        let linesPerSide = lengthInInches * lineResolution.rawValue
        return isDuplex ? (linesPerSide + Self.duplexExtraLines) * 2 : linesPerSide
    }

    var maxByteCount: Int { lineCount * Self.bytesPerLine }

    var descriptor: Data {
        let bitsPerPixel: UInt8 = 24
        let neutral: UInt8 = 0x80
        let feederWithColorFilter: UInt8 = 0xE0
        let normalExposure: UInt16 = 100
        let interleavedSides: UInt8 = 0x10
        let backgroundLines: UInt8 = 11

        var window = Data([0, 0])
        window.append(bigEndian: UInt16(Self.pixelResolution))
        window.append(bigEndian: UInt16(lineResolution.rawValue))
        window.append(Data(count: 8))
        window.append(bigEndian: UInt32(Self.pixelsPerLine * Self.baseUnitsPerInch / Self.pixelResolution))
        window.append(bigEndian: UInt32(lengthInInches * Self.baseUnitsPerInch))
        window.append(contentsOf: [neutral, neutral, neutral, 0, bitsPerPixel, 0, 0, 3])
        window.append(Data(count: 10))
        window.append(contentsOf: [0xFF, 0x1D, feederWithColorFilter, 0xFF, 0])
        window.append(bigEndian: UInt16(Self.bytesPerLine))
        window.append(bigEndian: UInt16(lineCount))
        window.append(contentsOf: [0x10, 0])
        for _ in 0..<RawPage.channelCount { window.append(bigEndian: normalExposure) }
        window.append(contentsOf: [isDuplex ? interleavedSides : 0, 0, 0, 0, backgroundLines, 1])
        window.append(Data(count: 8))
        return window
    }

    func pages(from blocks: [Data]) -> [RawPage] {
        let image = blocks.reduce(into: Data()) { $0 += $1 }
        guard isDuplex else { return [page(image, whiteLevels: Self.frontWhiteLevels)] }
        var sides = [Data(), Data()]
        let sideLength = Self.duplexBlockLines * Self.bytesPerLine
        for (index, start) in stride(from: 0, to: image.count, by: sideLength).enumerated() {
            sides[index % 2] += image[start..<min(start + sideLength, image.count)]
        }
        return [
            page(sides[0], whiteLevels: Self.frontWhiteLevels),
            page(Self.mirrored(sides[1]), whiteLevels: Self.rearWhiteLevels),
        ]
    }

    /// The rear sensor reads each line from right to left.
    private static func mirrored(_ samples: Data) -> Data {
        var samples = samples
        samples.withUnsafeMutableBytes { bytes in
            for start in stride(from: 0, to: bytes.count, by: pixelsPerLine) {
                bytes[start..<start + sensorPixels].reverse()
            }
        }
        return samples
    }

    private func page(_ samples: Data, whiteLevels: [UInt8]) -> RawPage {
        RawPage(
            samples: samples, pixelsPerLine: Self.pixelsPerLine, pixelResolution: Self.pixelResolution,
            lineResolution: lineResolution.rawValue, whiteLevels: whiteLevels)
    }
}

/// Every line holds all red samples, then all green, then all blue.
public struct RawPage: Equatable, Sendable {
    public static let channelCount = 3

    public let samples: Data
    public let pixelsPerLine: Int
    public let pixelResolution: Int
    public let lineResolution: Int
    /// What the sensor reports for white paper, per channel.
    public let whiteLevels: [UInt8]

    public var bytesPerLine: Int { pixelsPerLine * Self.channelCount }
    public var lineCount: Int { samples.count / bytesPerLine }

    public init(
        samples: Data, pixelsPerLine: Int, pixelResolution: Int, lineResolution: Int, whiteLevels: [UInt8]
    ) {
        self.samples = samples
        self.pixelsPerLine = pixelsPerLine
        self.pixelResolution = pixelResolution
        self.lineResolution = lineResolution
        self.whiteLevels = whiteLevels
    }
}

extension ScannerCommand {
    private static let maxImageBlockLength = 0x20_0000

    static let release = ScannerCommand([0x17, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    static let startScan = ScannerCommand([0x1B, 0, 0, 0, 0, 0x80, 0, 0, 0, 0])
    static let readImage: ScannerCommand = {
        let length = maxImageBlockLength / ScanWindow.bytesPerLine * ScanWindow.bytesPerLine
        return ScannerCommand([0x28, 0, 0, 0, 0x0A, 0x0D] + bigEndian24(length) + [0])
    }()

    static func prepareScan(_ window: ScanWindow) -> [ScannerCommand] {
        let descriptor = [UInt8](window.descriptor)
        let one: [UInt8] = [0x04, 0]
        let zero: [UInt8] = [0, 0]
        let identityMatrix = one + zero + zero + zero + one + zero + zero + zero + one
        return [
            send(dataType: 0x95, [0, 0]),
            send(dataType: 0x96, [0, 0]),
            send(dataType: 0x83, identityMatrix),
            ScannerCommand(
                [0x24, 0, 0, 0, 0, 0] + bigEndian24(descriptor.count + 8) + [0]
                    + [0, 0, 0, 0, 0, 0, 0, UInt8(descriptor.count)] + descriptor),
            ScannerCommand([0x16, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ]
    }

    private static func send(dataType: UInt8, _ payload: [UInt8]) -> ScannerCommand {
        ScannerCommand([0x2A, 0, dataType, 0, 0, 0] + bigEndian24(payload.count) + [0] + payload)
    }

    private static func bigEndian24(_ value: Int) -> [UInt8] {
        [UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
    }
}
