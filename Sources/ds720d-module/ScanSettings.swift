import DS720D
import Foundation

/// The raw values are TWAIN pixel types.
enum ColorMode: Int, CaseIterable {
    case blackAndWhite = 0
    case grayscale = 1
    case color = 2

    var channelCount: Int { self == .color ? 3 : 1 }
    var bitsPerChannel: Int { self == .blackAndWhite ? 1 : 8 }
    var bitsPerPixel: Int { channelCount * bitsPerChannel }
}

struct ScanSettings {
    enum Failure: Error, Equatable {
        case missing(String)
        case unsupported(String)
    }

    enum Destination {
        case file(DocumentTemplate)
        case strips
    }

    private static let paperWidthTolerance = 0.05

    let resolution: ScanWindow.LineResolution
    let colorMode: ColorMode
    let isDuplex: Bool
    let destination: Destination
    /// Sensor pixels.
    let columns: Range<Int>
    /// Scanner lines, counted from the top edge of the sheet.
    let lines: Range<Int>

    init(_ parameters: NSDictionary) throws {
        func number(_ key: String) throws -> Int {
            let entry = parameters[key]
            guard let number = ((entry as? NSDictionary)?["value"] ?? entry) as? Int else {
                throw Failure.missing(key)
            }
            return number
        }
        guard let resolution = ScanWindow.LineResolution(rawValue: try number("ICAP_XRESOLUTION")) else {
            throw Failure.unsupported("ICAP_XRESOLUTION")
        }
        guard let colorMode = ColorMode(rawValue: try number("ICAP_PIXELTYPE")) else {
            throw Failure.unsupported("ICAP_PIXELTYPE")
        }
        self.resolution = resolution
        self.colorMode = colorMode
        isDuplex = try number("CAP_DUPLEXENABLED") != 0
        let wantsStrips = parameters["progressNotificationWithScanData"] as? Bool ?? false
        destination = wantsStrips ? .strips : .file(try DocumentTemplate(parameters))

        let pixelScale = resolution.rawValue / ScanWindow.pixelResolution
        let x = try number("offsetX") / pixelScale
        let y = try number("offsetY")
        var columns = x..<x + max(try number("width") / pixelScale, 1)
        var lines = y..<y + max(try number("height"), 1)
        if x == 0, y == 0, !wantsStrips {
            if Double(columns.count) >= Double(RawStrip.sensorPixels) * (1 - Self.paperWidthTolerance) {
                columns = 0..<RawStrip.sensorPixels
            }
            // A paper size, not a hand-drawn selection: the feeder takes any length, so keep the whole sheet.
            lines = 0..<Int.max
        }
        self.columns = columns.clamped(to: 0..<RawStrip.sensorPixels)
        self.lines = lines
        guard !self.columns.isEmpty else { throw Failure.unsupported("offsetX") }
    }

    var pixelsPerRow: Int { columns.count * resolution.rawValue / ScanWindow.pixelResolution }
    var bytesPerRow: Int { (pixelsPerRow * colorMode.bitsPerPixel + 7) / 8 }

    /// The same part of the sheet, seen from behind.
    func columns(on side: Side) -> Range<Int> {
        switch side {
        case .front: columns
        case .rear: RawStrip.sensorPixels - columns.upperBound..<RawStrip.sensorPixels - columns.lowerBound
        }
    }
}
