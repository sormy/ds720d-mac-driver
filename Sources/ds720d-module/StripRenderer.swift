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
    /// Share of the lines that must be lit in a column. Ignores dust, keeps the edges of a crooked sheet.
    private static let minimumLitLineShare = 10
    private static let luminanceWeights: [Int32] = [77, 150, 29]
    private static let luminanceDivisor: Int32 = 256
    private static let blackThreshold: UInt8 = 128

    private let settings: ScanSettings
    private let columns: Range<Int>
    private let whiteTables: [[UInt8]]
    private var averager: LineAverager
    private var paperLineCount = 0
    private var averagedLineCount = 0
    private var litLineCounts: [Int]
    /// Dark lines, which belong to the sheet only if more of it follows.
    private var heldLines = Data()

    init(settings: ScanSettings, side: Side) {
        self.settings = settings
        columns = settings.columns(on: side)
        averager = LineAverager(settings.resolution)
        litLineCounts = [Int](repeating: 0, count: columns.count)
        whiteTables = side.whiteLevels.map { level in
            (0...255).map { UInt8(min($0 * 255 / Int(level), 255)) }
        }
    }

    /// Returns complete rows, or nothing while no part of the sheet has arrived.
    mutating func render(_ strip: RawStrip) throws -> Data {
        let lines = averager.average(croppedLines(takePaperLines(of: strip)))
        guard !lines.isEmpty else { return Data() }
        countLitLines([UInt8](lines))
        let planes = try (0..<RawStrip.channelCount).map { try plane($0, of: lines) }
        switch settings.colorMode {
        case .color: return Data(Self.interleaved(planes))
        case .grayscale: return Data(Self.luminance(planes))
        case .blackAndWhite:
            return Data(Self.bitmap(Self.luminance(planes), pixelsPerRow: settings.pixelsPerRow))
        }
    }

    /// The part of each row that shows paper.
    var paperPixels: Range<Int> {
        let isLit = { (count: Int) in count * Self.minimumLitLineShare >= averagedLineCount }
        guard settings.followsPaper, let first = litLineCounts.firstIndex(where: isLit),
            let last = litLineCounts.lastIndex(where: isLit)
        else { return 0..<settings.pixelsPerRow }
        return settings.resolution.pixels(
            fromColumns: first)..<settings.resolution.pixels(
                fromColumns: last + 1)
    }

    private mutating func countLitLines(_ lines: [UInt8]) {
        averagedLineCount += lines.count / RawStrip.bytesPerLine
        for start in stride(from: 0, to: lines.count, by: RawStrip.bytesPerLine) {
            for (index, column) in columns.enumerated() {
                let red = start + column
                let green = red + RawStrip.pixelsPerLine
                let blue = green + RawStrip.pixelsPerLine
                if max(lines[red], lines[green], lines[blue]) > Self.emptyFeederLevel {
                    litLineCounts[index] += 1
                }
            }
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

    private static func interleaved(_ planes: [[UInt8]]) -> [UInt8] {
        var output = [UInt8](repeating: 0, count: planes[0].count * planes.count)
        for (channel, plane) in planes.enumerated() {
            for index in plane.indices { output[index * planes.count + channel] = plane[index] }
        }
        return output
    }

    private static func luminance(_ planes: [[UInt8]]) -> [UInt8] {
        planes[0].indices.map { index in
            var sum: Int32 = 0
            for channel in planes.indices {
                sum += Int32(planes[channel][index]) * luminanceWeights[channel]
            }
            return UInt8(sum / luminanceDivisor)
        }
    }

    /// One bit per pixel, set for white.
    private static func bitmap(_ gray: [UInt8], pixelsPerRow: Int) -> [UInt8] {
        let bytesPerRow = (pixelsPerRow + 7) / 8
        var output = [UInt8](repeating: 0, count: bytesPerRow * (gray.count / pixelsPerRow))
        for index in gray.indices where gray[index] >= blackThreshold {
            let (y, x) = index.quotientAndRemainder(dividingBy: pixelsPerRow)
            output[y * bytesPerRow + x / 8] |= 0x80 >> UInt8(x % 8)
        }
        return output
    }

    private static func check(_ error: vImage_Error) throws {
        guard error == kvImageNoError else { throw Failure.conversion(error) }
    }
}
