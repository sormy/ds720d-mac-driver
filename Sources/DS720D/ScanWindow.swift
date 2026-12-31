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
    private static let baseUnitsPerInch = 1200
    private static let duplexExtraLines = 8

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

    var maxByteCount: Int { lineCount * RawStrip.bytesPerLine }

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
        window.append(
            bigEndian: UInt32(RawStrip.pixelsPerLine * Self.baseUnitsPerInch / Self.pixelResolution))
        window.append(bigEndian: UInt32(lengthInInches * Self.baseUnitsPerInch))
        window.append(contentsOf: [neutral, neutral, neutral, 0, bitsPerPixel, 0, 0, 3])
        window.append(Data(count: 10))
        window.append(contentsOf: [0xFF, 0x1D, feederWithColorFilter, 0xFF, 0])
        window.append(bigEndian: UInt16(RawStrip.bytesPerLine))
        window.append(bigEndian: UInt16(lineCount))
        window.append(contentsOf: [0x10, 0])
        for _ in 0..<RawStrip.channelCount { window.append(bigEndian: normalExposure) }
        window.append(contentsOf: [isDuplex ? interleavedSides : 0, 0, 0, 0, backgroundLines, 1])
        window.append(Data(count: 8))
        return window
    }
}

extension ScannerCommand {
    private static let maxImageBlockLength = 0x20_0000

    static let release = ScannerCommand([0x17, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    static let startScan = ScannerCommand([0x1B, 0, 0, 0, 0, 0x80, 0, 0, 0, 0])
    static let readImage: ScannerCommand = {
        let length = maxImageBlockLength / RawStrip.bytesPerLine * RawStrip.bytesPerLine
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
