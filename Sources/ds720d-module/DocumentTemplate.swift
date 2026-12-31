import CoreGraphics
import DS720D
import Foundation
import ImageIO

/// Where and how an app wants its pages saved.
struct DocumentTemplate {
    enum Failure: Error {
        case cannotEncode
    }

    private static let jpegQuality = 0.9
    private static let formatWithoutBitmaps = "public.heic"

    let folder: URL
    let name: String
    let fileExtension: String
    let format: String
    /// EXIF orientations of the front and the rear.
    let orientations: [Side: Int]

    init(_ parameters: NSDictionary) throws {
        func text(_ key: String) throws -> String {
            guard let text = parameters[key] as? String else { throw ScanSettings.Failure.missing(key) }
            return text
        }
        folder = URL(fileURLWithPath: (try text("document folder") as NSString).expandingTildeInPath)
        name = try text("document name")
        fileExtension = try text("document extension")
        format = try text("document format")
        let upright = Int(CGImagePropertyOrientation.up.rawValue)
        orientations = [
            .front: parameters["oddPageOrientation"] as? Int ?? upright,
            .rear: parameters["evenPageOrientation"] as? Int ?? upright,
        ]
    }

    func write(
        _ rows: Data, showing pixels: Range<Int>, of side: Side, settings: ScanSettings
    ) throws -> URL {
        let url = unusedURL()
        let resolution = settings.resolution.rawValue
        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: Self.jpegQuality,
            kCGImagePropertyDPIWidth: resolution,
            kCGImagePropertyDPIHeight: resolution,
            kCGImagePropertyOrientation: orientations[side] ?? 1,
        ]
        guard
            let image = Self.image(rows, showing: pixels, settings: settings).flatMap(encodable),
            let destination = CGImageDestinationCreateWithURL(url as CFURL, format as CFString, 1, nil)
        else { throw Failure.cannotEncode }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.cannotEncode }
        return url
    }

    private func unusedURL() -> URL {
        var url = folder.appendingPathComponent("\(name).\(fileExtension)")
        var number = 1
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) \(number).\(fileExtension)")
            number += 1
        }
        return url
    }

    private func encodable(_ image: CGImage) -> CGImage? {
        guard format == Self.formatWithoutBitmaps, image.bitsPerPixel == 1, let colorSpace = image.colorSpace
        else { return image }
        let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.none.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context?.makeImage()
    }

    private static func image(_ rows: Data, showing pixels: Range<Int>, settings: ScanSettings) -> CGImage? {
        let mode = settings.colorMode
        let firstByte = pixels.lowerBound * mode.bitsPerPixel / 8
        let width = pixels.upperBound - firstByte * 8 / mode.bitsPerPixel
        let bytesPerRow = (width * mode.bitsPerPixel + 7) / 8
        var visible = Data(capacity: rows.count / settings.bytesPerRow * bytesPerRow)
        for start in stride(from: rows.startIndex + firstByte, to: rows.endIndex, by: settings.bytesPerRow) {
            visible += rows[start..<start + bytesPerRow]
        }
        guard let provider = CGDataProvider(data: visible as CFData),
            let colorSpace = CGColorSpace(
                name: mode == .color ? CGColorSpace.sRGB : CGColorSpace.genericGrayGamma2_2)
        else { return nil }
        return CGImage(
            width: width, height: rows.count / settings.bytesPerRow,
            bitsPerComponent: mode.bitsPerChannel, bitsPerPixel: mode.bitsPerPixel,
            bytesPerRow: bytesPerRow, space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
            decode: nil,
            shouldInterpolate: false, intent: .defaultIntent)
    }
}
