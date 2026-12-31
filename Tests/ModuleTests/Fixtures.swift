import DS720D
import Foundation

@testable import ds720d_module

func parameters(_ changes: [String: Any] = [:]) -> NSDictionary {
    let defaults: [String: Any] = [
        "ICAP_XRESOLUTION": ["type": "TWON_ONEVALUE", "value": 300],
        "ICAP_PIXELTYPE": ["type": "TWON_ONEVALUE", "value": ColorMode.color.rawValue],
        "CAP_DUPLEXENABLED": ["type": "TWON_ONEVALUE", "value": 0],
        "offsetX": 0, "offsetY": 0, "width": 2550, "height": 3300,
        "document folder": NSTemporaryDirectory(), "document name": UUID().uuidString,
        "document extension": "png", "document format": "public.png",
    ]
    return defaults.merging(changes) { $1 } as NSDictionary
}

/// White paper, except for a red left half, surrounded by empty feeder lines and columns.
func strip(
    emptyBefore: Int = 0, paper: Int, emptyAfter: Int = 0, side: Side = .front,
    columns: Range<Int> = 0..<RawStrip.sensorPixels
) -> RawStrip {
    let half = columns.count / 2
    let before = Data(count: columns.lowerBound)
    let after = Data(count: RawStrip.pixelsPerLine - columns.upperBound)
    let line = side.whiteLevels.enumerated().reduce(into: Data()) { line, channel in
        line += before + Data(repeating: channel.offset == 0 ? channel.element : 30, count: half)
        line += Data(repeating: channel.element, count: columns.count - half) + after
    }
    let sensorNoise = Data(count: RawStrip.bytesPerLine - 10) + Data(repeating: 23, count: 10)
    let lines =
        Array(repeating: sensorNoise, count: emptyBefore) + Array(repeating: line, count: paper)
        + Array(repeating: sensorNoise, count: emptyAfter)
    return RawStrip(side: side, samples: lines.reduce(into: Data()) { $0 += $1 })
}
