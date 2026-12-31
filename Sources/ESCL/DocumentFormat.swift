import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum DocumentFormat: String, CaseIterable {
    case jpeg = "image/jpeg"
    case pdf = "application/pdf"

    enum Failure: Error {
        case cannotEncode
    }

    private static let jpegQuality = 0.9
    private static let pointsPerInch = 72.0

    func encode(_ page: PageImage) throws -> Data {
        guard let image = page.cgImage else { throw Failure.cannotEncode }
        let output = NSMutableData()
        switch self {
        case .jpeg: try writeJPEG(image, resolution: page.resolution, to: output)
        case .pdf: try writePDF(image, resolution: page.resolution, to: output)
        }
        return output as Data
    }

    private func writeJPEG(_ image: CGImage, resolution: Int, to output: NSMutableData) throws {
        let properties: [CFString: Double] = [
            kCGImageDestinationLossyCompressionQuality: Self.jpegQuality,
            kCGImagePropertyDPIWidth: Double(resolution),
            kCGImagePropertyDPIHeight: Double(resolution),
        ]
        guard
            let destination = CGImageDestinationCreateWithData(
                output, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Failure.cannotEncode }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.cannotEncode }
    }

    private func writePDF(_ image: CGImage, resolution: Int, to output: NSMutableData) throws {
        let scale = Self.pointsPerInch / Double(resolution)
        var page = CGRect(
            x: 0, y: 0, width: Double(image.width) * scale, height: Double(image.height) * scale)
        guard let consumer = CGDataConsumer(data: output),
            let context = CGContext(consumer: consumer, mediaBox: &page, nil)
        else { throw Failure.cannotEncode }
        context.beginPDFPage(nil)
        context.draw(image, in: page)
        context.endPDFPage()
        context.closePDF()
    }
}

extension PageImage {
    fileprivate var cgImage: CGImage? {
        let (bitsPerComponent, components) =
            switch colorMode {
            case .blackAndWhite: (1, 1)
            case .grayscale: (8, 1)
            case .color: (8, 3)
            }
        let bitsPerPixel = bitsPerComponent * components
        guard let provider = CGDataProvider(data: pixels as CFData),
            let colorSpace = CGColorSpace(
                name: colorMode == .color ? CGColorSpace.sRGB : CGColorSpace.genericGrayGamma2_2)
        else { return nil }
        let blackIsSet: [CGFloat] = [1, 0]
        return blackIsSet.withUnsafeBufferPointer { inverted in
            CGImage(
                width: width, height: height, bitsPerComponent: bitsPerComponent,
                bitsPerPixel: bitsPerPixel, bytesPerRow: (width * bitsPerPixel + 7) / 8,
                space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider, decode: colorMode == .blackAndWhite ? inverted.baseAddress : nil,
                shouldInterpolate: false, intent: .defaultIntent)
        }
    }
}
