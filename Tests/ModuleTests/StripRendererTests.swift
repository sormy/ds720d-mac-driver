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

@Test(arguments: [300, 600], ColorMode.allCases)
func stripsAddUpToTheWholePage(resolution: Int, mode: ColorMode) throws {
    let changes = ["ICAP_XRESOLUTION": resolution, "ICAP_PIXELTYPE": mode.rawValue]
    let (rows, settings) = try render([strip(paper: 80), strip(paper: 80)], changes)
    let (whole, _) = try render([strip(paper: 160)], changes)
    #expect(rows == whole)
    #expect(rows.count == 160 * settings.bytesPerRow)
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
