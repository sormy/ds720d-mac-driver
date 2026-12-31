import Foundation
import ImageIO
import Testing

@testable import ds720d_module

private let height = 40

private func write(_ changes: [String: Any], showing pixels: Range<Int>) throws -> [CFString: Any] {
    let settings = try ScanSettings(parameters(changes))
    guard case .file(let document) = settings.destination else { throw ScanSettings.Failure.missing("file") }
    let rows = Data(repeating: 255, count: height * settings.bytesPerRow)
    let first = try document.write(rows, showing: pixels, of: .front, settings: settings)
    let second = try document.write(rows, showing: pixels, of: .rear, settings: settings)
    defer { for url in [first, second] { try? FileManager.default.removeItem(at: url) } }
    #expect(first != second)
    let source = try #require(CGImageSourceCreateWithURL(first as CFURL, nil))
    return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
}

@Test(
    arguments: ["public.jpeg", "public.png", "public.tiff", "public.heic", "public.jpeg-2000"],
    ColorMode.allCases)
func pagesAreSavedInEveryFormat(format: String, mode: ColorMode) throws {
    let changes: [String: Any] = [
        "document format": format, "ICAP_PIXELTYPE": mode.rawValue, "ICAP_XRESOLUTION": 600, "width": 5100,
    ]
    let properties = try write(changes, showing: 3..<1004)
    // Black and white pages start at a whole byte.
    #expect(properties[kCGImagePropertyPixelWidth] as? Int == (mode == .blackAndWhite ? 1004 : 1001))
    #expect(properties[kCGImagePropertyPixelHeight] as? Int == height)
}

@Test func resolutionAndOrientationAreRecorded() throws {
    let properties = try write(
        ["document format": "public.jpeg", "oddPageOrientation": 6], showing: 0..<2556)
    #expect(properties[kCGImagePropertyDPIWidth] as? Double == 300)
    #expect(properties[kCGImagePropertyOrientation] as? Int == 6)
}

@Test func pdfHasThePaperSize() throws {
    let settings = try ScanSettings(
        parameters(["document format": "com.adobe.pdf", "document extension": "pdf"]))
    guard case .file(let document) = settings.destination else { return }
    let url = try document.write(
        Data(repeating: 255, count: 300 * settings.bytesPerRow), showing: 0..<600, of: .front,
        settings: settings)
    defer { try? FileManager.default.removeItem(at: url) }
    let page = try #require(CGPDFDocument(url as CFURL)?.page(at: 1))
    #expect(page.getBoxRect(.mediaBox).size == CGSize(width: 144, height: 72))
}
