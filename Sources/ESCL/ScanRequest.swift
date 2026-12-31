import Foundation

/// The parts of an eSCL `ScanSettings` document this scanner acts on.
struct ScanRequest: Equatable {
    enum Failure: Error {
        case malformed
    }

    private static let paperWidthTolerance = 0.05

    let settings: ScanSettings
    let format: DocumentFormat

    init(xml: Data, scanner: ScannerDescription) throws {
        let document = try XMLDocument(data: xml)
        func text(_ name: String) throws -> String? {
            try document.nodes(forXPath: "//*[local-name()='\(name)']").first?.stringValue?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func number(_ name: String, default fallback: Int) throws -> Int {
            guard let text = try text(name) else { return fallback }
            guard let number = Int(text), number >= 0 else { throw Failure.malformed }
            return number
        }

        let isDuplex = try text("Duplex") == "true"
        var limit = scanner.maxArea
        if isDuplex { limit.height = scanner.maxDuplexHeight }
        let x = min(try number("XOffset", default: 0), limit.width - 1)
        let y = min(try number("YOffset", default: 0), limit.height - 1)
        var area = ScanArea(
            x: x, y: y,
            width: min(max(try number("Width", default: limit.width), 1), limit.width - x),
            height: min(max(try number("Height", default: limit.height), 1), limit.height - y))
        if x == 0 && y == 0 {
            if Double(area.width) >= Double(limit.width) * (1 - Self.paperWidthTolerance) {
                area.width = limit.width
            }
            // A paper size, not a hand-drawn selection: the feeder takes any length, so keep the whole sheet.
            area.height = limit.height
        }

        let wanted = try number("XResolution", default: ScanArea.unitsPerInch)
        guard let resolution = scanner.resolutions.min(by: { abs($0 - wanted) < abs($1 - wanted) }) else {
            throw Failure.malformed
        }
        settings = ScanSettings(
            area: area, resolution: resolution,
            colorMode: try text("ColorMode").flatMap(ColorMode.init) ?? .color,
            isDuplex: isDuplex)
        format =
            try (text("DocumentFormatExt") ?? text("DocumentFormat")).flatMap(DocumentFormat.init) ?? .jpeg
    }
}
