import DS720D
import Foundation
import Testing

@testable import ds720d_module

private func render(_ strips: [RawStrip], _ changes: [String: Any] = [:]) throws -> (Data, ScanSettings) {
    let settings = try ScanSettings(parameters(changes))
    var renderer = StripRenderer(settings: settings, side: strips[0].side)
    return (try strips.reduce(into: Data()) { $0 += try renderer.render($1) }, settings)
}

@Test(arguments: Side.allCases)
func emptyFeederLinesAreTrimmedAndPaperIsWhite(side: Side) throws {
    let (rows, settings) = try render([
        strip(emptyBefore: 80, paper: 0, side: side), strip(emptyBefore: 20, paper: 60, side: side),
        strip(paper: 10, emptyAfter: 70, side: side), strip(emptyBefore: 80, paper: 0, side: side),
    ])
    #expect(rows.count == 70 * settings.bytesPerRow)
    #expect(rows.prefix(1) == Data([255]))
    #expect(rows.suffix(3) == Data([255, 255, 255]))
}

@Test func darkPartOfTheSheetIsKept() throws {
    let (rows, settings) = try render([strip(paper: 50, emptyAfter: 30), strip(paper: 80)])
    #expect(rows.count == 160 * settings.bytesPerRow)
}

@Test(arguments: [150, 200, 300, 600], ColorMode.allCases)
func stripsAddUpToTheWholePage(resolution: Int, mode: ColorMode) throws {
    let changes = ["ICAP_XRESOLUTION": resolution, "ICAP_PIXELTYPE": mode.rawValue]
    let (rows, settings) = try render([strip(paper: 80), strip(paper: 80)], changes)
    let (whole, _) = try render([strip(paper: 160)], changes)
    #expect(rows == whole)
    #expect(rows.count == settings.resolution.rows(fromLines: 160) * settings.bytesPerRow)
}

@Test func blackAndWhiteSetsBitsForWhite() throws {
    let (rows, _) = try render([strip(paper: 1)], ["ICAP_PIXELTYPE": ColorMode.blackAndWhite.rawValue])
    #expect(rows.first == 0)
    #expect(rows[rows.count - 2] == 0xFF)
}

@Test func selectionIsCroppedAcrossStrips() throws {
    let (rows, settings) = try render(
        [strip(paper: 80), strip(paper: 80)],
        ["offsetX": 1300, "offsetY": 70, "width": 50, "height": 30])
    #expect(rows.count == 30 * settings.bytesPerRow)
    #expect(rows.allSatisfy { $0 == 255 })
}

@Test(
    arguments: Side.allCases, [(150, 150..<500), (200, 200..<666), (300, 300..<1000), (600, 600..<2000)])
func pagesAreAsWideAsThePaper(side: Side, scan: (resolution: Int, pixels: Range<Int>)) throws {
    let settings = try ScanSettings(
        parameters(["ICAP_XRESOLUTION": scan.resolution, "width": scan.resolution * 17 / 2]))
    var renderer = StripRenderer(settings: settings, side: side)
    _ = try renderer.render(strip(paper: 75, side: side, columns: 300..<1000))
    _ = try renderer.render(strip(paper: 5, side: side, columns: 100..<1000))
    #expect(renderer.paperPixels == scan.pixels)
}

@Test func selectionKeepsItsWidth() throws {
    let settings = try ScanSettings(parameters(["offsetX": 100, "width": 500]))
    var renderer = StripRenderer(settings: settings, side: .front)
    _ = try renderer.render(strip(paper: 80, columns: 300..<400))
    #expect(renderer.paperPixels == 0..<500)
}
