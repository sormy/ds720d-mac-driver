import DS720D
import ESCL
import Foundation
import Testing

@testable import ds720d_agent

private let width = 300
private let paperLines = 150

/// A half-red, half-white sheet with empty feeder lines around it.
private func rawPage(emptyLines: Int = 20, whiteLevels: [UInt8] = [255, 255, 255]) -> RawPage {
    let red = Data(repeating: 200, count: width)
    let other = Data(repeating: 30, count: width / 2) + Data(repeating: 200, count: width / 2)
    let sensorNoise = Data(count: width * 3 - 10) + Data(repeating: 23, count: 10)
    let empty = (0..<emptyLines).reduce(into: Data()) { data, _ in data += sensorNoise }
    let paper = (0..<paperLines).reduce(into: Data()) { data, _ in data += red + other + other }
    return RawPage(
        samples: empty + paper + empty, pixelsPerLine: width, pixelResolution: 300, lineResolution: 300,
        whiteLevels: whiteLevels)
}

private func settings(
    _ mode: ColorMode, resolution: Int = 300, area: ScanArea = ScanArea(x: 0, y: 0, width: 300, height: 4200)
) -> ScanSettings {
    ScanSettings(area: area, resolution: resolution, colorMode: mode, isDuplex: false)
}

@Test func emptyFeederLinesAreTrimmed() throws {
    let image = try PageRenderer(settings: settings(.color)).render(rawPage())
    #expect((image.width, image.height) == (width, paperLines))
    #expect(Array(image.pixels.prefix(3)) == [200, 30, 30])
    #expect(Array(image.pixels.suffix(3)) == [200, 200, 200])
}

@Test(arguments: [(75, 75, 37), (150, 150, 75), (600, 600, 300)])
func pageIsScaledToResolution(resolution: Int, width: Int, height: Int) throws {
    let image = try PageRenderer(settings: settings(.grayscale, resolution: resolution)).render(rawPage())
    #expect((image.width, image.height) == (width, height))
    #expect(image.pixels.count == width * height)
}

@Test func blackAndWhitePacksDarkPixelsAsSetBits() throws {
    let image = try PageRenderer(settings: settings(.blackAndWhite)).render(rawPage())
    #expect(image.pixels.count == 38 * paperLines)
    #expect(image.pixels[0] == 0xFF)
    #expect(image.pixels[30] == 0)
}

@Test func requestedAreaIsCropped() throws {
    let area = ScanArea(x: 200, y: 100, width: 50, height: 500)
    let image = try PageRenderer(settings: settings(.color, area: area)).render(rawPage())
    #expect((image.width, image.height) == (50, 50))
    #expect(Array(image.pixels.prefix(3)) == [200, 200, 200])
}

@Test func pageWithoutPaperIsRejected() {
    let empty = RawPage(
        samples: Data(count: 9000), pixelsPerLine: 300, pixelResolution: 300, lineResolution: 300,
        whiteLevels: [255, 255, 255])
    #expect(throws: PageRenderer.Failure.self) { try PageRenderer(settings: settings(.color)).render(empty) }
}

@Test func paperIsStretchedToWhite() throws {
    let page = rawPage(whiteLevels: [200, 190, 255])
    let image = try PageRenderer(settings: settings(.color)).render(page)
    #expect(Array(image.pixels.suffix(3)) == [255, 255, 200])
}
