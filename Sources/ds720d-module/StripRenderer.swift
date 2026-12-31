import Accelerate
import DS720D
import Foundation

/// Turns the raw strips of one side into image rows, without the empty lines around the sheet.
struct StripRenderer {
    enum Failure: Error {
        case conversion(vImage_Error)
    }

    private static let emptyFeederLevel: UInt8 = 24
    private static let minimumLitSamples = RawStrip.bytesPerLine / 50
    private static let luminanceWeights: [Int32] = [77, 150, 29]
    private static let luminanceDivisor: Int32 = 256
    private static let blackThreshold: UInt8 = 128

    private let settings: ScanSettings
    private let columns: Range<Int>
    private let whiteTables: [[UInt8]]
    private var paperLineCount = 0
    /// Dark lines, which belong to the sheet only if more of it follows.
    private var heldLines = Data()

    init(settings: ScanSettings, side: Side) {
        self.settings = settings
        columns = settings.columns(on: side)
        whiteTables = side.whiteLevels.map { level in
            (0...255).map { UInt8(min($0 * 255 / Int(level), 255)) }
        }
    }

    /// Returns complete rows, or nothing while no part of the sheet has arrived.
    mutating func render(_ strip: RawStrip) throws -> Data {
        let lines = croppedLines(takePaperLines(of: strip))
        guard !lines.isEmpty else { return Data() }
        let planes = try (0..<RawStrip.channelCount).map { try plane($0, of: lines) }
        switch settings.colorMode {
        case .color: return Self.interleaved(planes)
        case .grayscale: return Self.luminance(planes)
        case .blackAndWhite: return Self.bitmap(Self.luminance(planes), pixelsPerRow: settings.pixelsPerRow)
        }
    }

    private mutating func takePaperLines(of strip: RawStrip) -> Data {
        var paper = Data()
        for start in stride(
            from: strip.samples.startIndex, to: strip.samples.endIndex, by: RawStrip.bytesPerLine)
        {
            let line = strip.samples[start..<start + RawStrip.bytesPerLine]
            if Self.isPaper(line) {
                paper += heldLines + line
                heldLines = Data()
            } else if paperLineCount > 0 || !paper.isEmpty {
                heldLines += line
            }
        }
        return paper
    }

    private static func isPaper(_ line: Data) -> Bool {
        line.withUnsafeBytes { samples in
            var lit = 0
            for sample in samples where sample > emptyFeederLevel { lit += 1 }
            return lit > minimumLitSamples
        }
    }

    private mutating func croppedLines(_ paper: Data) -> Data {
        let first = paperLineCount
        paperLineCount += paper.count / RawStrip.bytesPerLine
        let wanted = (first..<paperLineCount).clamped(to: settings.lines)
        guard !wanted.isEmpty else { return Data() }
        return Data(
            paper[
                (wanted.lowerBound - first) * RawStrip.bytesPerLine..<(wanted.upperBound - first)
                    * RawStrip.bytesPerLine])
    }

    private func plane(_ channel: Int, of lines: Data) throws -> [UInt8] {
        let height = lines.count / RawStrip.bytesPerLine
        var lines = lines
        var output = [UInt8](repeating: 0, count: settings.pixelsPerRow * height)
        try lines.withUnsafeMutableBytes { input in
            try output.withUnsafeMutableBytes { output in
                let start = channel * RawStrip.pixelsPerLine + columns.lowerBound
                var source = vImage_Buffer(
                    data: input.baseAddress! + start, height: vImagePixelCount(height),
                    width: vImagePixelCount(columns.count), rowBytes: RawStrip.bytesPerLine)
                var target = vImage_Buffer(
                    data: output.baseAddress, height: vImagePixelCount(height),
                    width: vImagePixelCount(settings.pixelsPerRow), rowBytes: settings.pixelsPerRow)
                try Self.check(
                    vImageScale_Planar8(&source, &target, nil, vImage_Flags(kvImageHighQualityResampling)))
                var scaled = target
                try Self.check(vImageTableLookUp_Planar8(&scaled, &target, whiteTables[channel], 0))
            }
        }
        return output
    }

    private static func interleaved(_ planes: [[UInt8]]) -> Data {
        var output = Data(count: planes[0].count * planes.count)
        output.withUnsafeMutableBytes { bytes in
            for (channel, plane) in planes.enumerated() {
                for index in plane.indices { bytes[index * planes.count + channel] = plane[index] }
            }
        }
        return output
    }

    private static func luminance(_ planes: [[UInt8]]) -> Data {
        let (red, green, blue) = (planes[0], planes[1], planes[2])
        var output = Data(count: red.count)
        output.withUnsafeMutableBytes { bytes in
            for index in red.indices {
                let sum =
                    Int32(red[index]) * luminanceWeights[0] + Int32(green[index]) * luminanceWeights[1]
                    + Int32(blue[index]) * luminanceWeights[2]
                bytes[index] = UInt8(sum / luminanceDivisor)
            }
        }
        return output
    }

    /// One bit per pixel, set for white.
    private static func bitmap(_ gray: Data, pixelsPerRow: Int) -> Data {
        let bytesPerRow = (pixelsPerRow + 7) / 8
        let height = gray.count / pixelsPerRow
        var output = Data(count: bytesPerRow * height)
        output.withUnsafeMutableBytes { bits in
            gray.withUnsafeBytes { samples in
                for y in 0..<height {
                    for x in 0..<pixelsPerRow where samples[y * pixelsPerRow + x] >= blackThreshold {
                        bits[y * bytesPerRow + x / 8] |= 0x80 >> UInt8(x % 8)
                    }
                }
            }
        }
        return output
    }

    private static func check(_ error: vImage_Error) throws {
        guard error == kvImageNoError else { throw Failure.conversion(error) }
    }
}
