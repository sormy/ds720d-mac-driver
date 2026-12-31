import Accelerate
import DS720D
import ESCL
import Foundation

/// Turns raw scanner lines into the image a client asked for.
struct PageRenderer {
    enum Failure: Error {
        case emptyPage
        case conversion(vImage_Error)
    }

    private static let emptyFeederLevel: UInt8 = 24
    private static let minimumLitSamples = 0.02
    private static let luminanceWeights: [Int16] = [77, 150, 29]
    private static let luminanceDivisor: Int32 = 256
    private static let blackThreshold: UInt8 = 128

    let settings: ScanSettings

    func render(_ page: RawPage) throws -> PageImage {
        let paper = Self.paperLines(of: page)
        let area = settings.area
        let toLines = { (units: Int) in units * page.lineResolution / ScanArea.unitsPerInch }
        let toPixels = { (units: Int) in units * page.pixelResolution / ScanArea.unitsPerInch }
        let lines = (paper.lowerBound + toLines(area.y)..<paper.lowerBound + toLines(area.y + area.height))
            .clamped(to: paper)
        let columns = (toPixels(area.x)..<toPixels(area.x + area.width)).clamped(to: 0..<page.pixelsPerLine)
        let width = columns.count * settings.resolution / page.pixelResolution
        let height = lines.count * settings.resolution / page.lineResolution
        guard width > 0, height > 0 else { throw Failure.emptyPage }

        var samples = page.samples
        let planes = try samples.withUnsafeMutableBytes { bytes in
            try (0..<RawPage.channelCount).map { channel in
                let start =
                    lines.lowerBound * page.bytesPerLine + channel * page.pixelsPerLine + columns.lowerBound
                let source = vImage_Buffer(
                    data: bytes.baseAddress! + start, height: vImagePixelCount(lines.count),
                    width: vImagePixelCount(columns.count), rowBytes: page.bytesPerLine)
                var plane = try Plane(scaling: source, width: width, height: height)
                try plane.stretch(toWhite: page.whiteLevels[channel])
                return plane
            }
        }
        return PageImage(
            width: width, height: height, resolution: settings.resolution, colorMode: settings.colorMode,
            pixels: try pixels(planes))
    }

    /// The scanner starts before the sheet arrives and stops after it has left.
    private static func paperLines(of page: RawPage) -> Range<Int> {
        page.samples.withUnsafeBytes { bytes in
            let isPaper = { (line: Int) in
                let row = bytes[line * page.bytesPerLine..<(line + 1) * page.bytesPerLine]
                let lit = row.count { $0 > emptyFeederLevel }
                return Double(lit) > minimumLitSamples * Double(row.count)
            }
            let lines = 0..<page.lineCount
            guard let first = lines.first(where: isPaper), let last = lines.last(where: isPaper) else {
                return 0..<0
            }
            return first..<last + 1
        }
    }

    private func pixels(_ planes: [Plane]) throws -> Data {
        switch settings.colorMode {
        case .color: try Self.interleaved(planes)
        case .grayscale: try Self.luminance(planes).samples
        case .blackAndWhite: Self.bitmap(try Self.luminance(planes))
        }
    }

    private static func interleaved(_ planes: [Plane]) throws -> Data {
        var red = planes[0]
        var green = planes[1]
        var blue = planes[2]
        let rowBytes = red.width * RawPage.channelCount
        var output = Data(count: rowBytes * red.height)
        try red.withBuffer { red in
            try green.withBuffer { green in
                try blue.withBuffer { blue in
                    try output.withUnsafeMutableBytes { bytes in
                        var target = vImage_Buffer(
                            data: bytes.baseAddress, height: red.height, width: red.width, rowBytes: rowBytes)
                        try check(vImageConvert_Planar8toRGB888(&red, &green, &blue, &target, 0))
                    }
                }
            }
        }
        return output
    }

    private static func luminance(_ planes: [Plane]) throws -> Plane {
        var result = planes[0]
        let channels = planes.map(\.samples)
        result.samples.withUnsafeMutableBytes { output in
            channels[0].withUnsafeBytes { red in
                channels[1].withUnsafeBytes { green in
                    channels[2].withUnsafeBytes { blue in
                        for index in output.indices {
                            let sum =
                                Int32(red[index]) * Int32(luminanceWeights[0])
                                + Int32(green[index]) * Int32(luminanceWeights[1])
                                + Int32(blue[index]) * Int32(luminanceWeights[2])
                            output[index] = UInt8(sum / luminanceDivisor)
                        }
                    }
                }
            }
        }
        return result
    }

    private static func bitmap(_ gray: Plane) -> Data {
        let rowBytes = (gray.width + 7) / 8
        var output = Data(count: rowBytes * gray.height)
        output.withUnsafeMutableBytes { bits in
            gray.samples.withUnsafeBytes { samples in
                for y in 0..<gray.height {
                    for x in 0..<gray.width where samples[y * gray.width + x] < blackThreshold {
                        bits[y * rowBytes + x / 8] |= 0x80 >> UInt8(x % 8)
                    }
                }
            }
        }
        return output
    }

    fileprivate static func check(_ error: vImage_Error) throws {
        guard error == kvImageNoError else { throw Failure.conversion(error) }
    }
}

private struct Plane {
    let width: Int
    let height: Int
    var samples: Data

    init(scaling source: vImage_Buffer, width: Int, height: Int) throws {
        self.width = width
        self.height = height
        samples = Data(count: width * height)
        var source = source
        try withBuffer { target in
            try PageRenderer.check(
                vImageScale_Planar8(&source, &target, nil, vImage_Flags(kvImageHighQualityResampling)))
        }
    }

    mutating func stretch(toWhite whiteLevel: UInt8) throws {
        let table = (0...255).map { UInt8(min($0 * 255 / Int(whiteLevel), 255)) }
        try withBuffer { buffer in
            var target = buffer
            try PageRenderer.check(vImageTableLookUp_Planar8(&buffer, &target, table, 0))
        }
    }

    mutating func withBuffer<Result>(_ body: (inout vImage_Buffer) throws -> Result) rethrows -> Result {
        let (width, height) = (width, height)
        return try samples.withUnsafeMutableBytes { bytes in
            var buffer = vImage_Buffer(
                data: bytes.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width),
                rowBytes: width)
            return try body(&buffer)
        }
    }
}
