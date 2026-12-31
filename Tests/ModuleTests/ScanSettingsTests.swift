import Foundation
import Testing

@testable import ds720d_module

private func setting(_ value: Int) -> [String: Any] { ["type": "TWON_ONEVALUE", "value": value] }

@Test(arguments: [(2550, 0..<2556), (2480, 0..<2556), (1240, 0..<1240)])
func paperSizeKeepsTheWholeLength(width: Int, columns: Range<Int>) throws {
    let settings = try ScanSettings(parameters(["width": width]))
    #expect(settings.columns == columns)
    #expect(settings.lines == 0..<Int.max)
}

@Test func stripsFollowTheRequestExactly() throws {
    let settings = try ScanSettings(parameters(["progressNotificationWithScanData": true]))
    #expect(settings.columns == 0..<2550)
    #expect(settings.lines == 0..<3300)
}

@Test func handDrawnSelectionIsCropped() throws {
    let settings = try ScanSettings(
        parameters([
            "ICAP_XRESOLUTION": setting(600), "offsetX": 200, "offsetY": 400, "width": 1000, "height": 600,
        ]))
    #expect(settings.columns == 100..<600)
    #expect(settings.lines == 400..<1000)
    #expect(settings.columns(on: .rear) == 1956..<2456)
    #expect(settings.pixelsPerRow == 1000)
}

@Test(arguments: [(150, 1278, 100..<200, 200..<400), (200, 1704, 75..<150, 150..<300)])
func lowResolutionsCoverTheSameArea(resolution: Int, width: Int, columns: Range<Int>, lines: Range<Int>)
    throws
{
    let whole = try ScanSettings(parameters(["ICAP_XRESOLUTION": resolution, "width": resolution * 17 / 2]))
    #expect(whole.pixelsPerRow == width)
    let selection = try ScanSettings(
        parameters([
            "ICAP_XRESOLUTION": resolution, "offsetX": 50, "offsetY": 100, "width": 50, "height": 100,
        ]))
    #expect(selection.columns == columns)
    #expect(selection.lines == lines)
}

@Test(arguments: [(ColorMode.color, 7668), (.grayscale, 2556), (.blackAndWhite, 320)])
func rowsArePacked(mode: ColorMode, bytesPerRow: Int) throws {
    let settings = try ScanSettings(parameters(["ICAP_PIXELTYPE": setting(mode.rawValue)]))
    #expect(settings.bytesPerRow == bytesPerRow)
}

@Test(arguments: ["ICAP_XRESOLUTION", "ICAP_PIXELTYPE"])
func unsupportedValuesAreRejected(key: String) {
    #expect(throws: ScanSettings.Failure.unsupported(key)) {
        try ScanSettings(parameters([key: setting(75)]))
    }
}
