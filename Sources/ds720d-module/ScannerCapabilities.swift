import DS720D
import Foundation

/// What the scanner offers, in the TWAIN terms Image Capture uses.
enum ScannerCapabilities {
    static let documentFeeder = 3
    /// Default, US Letter, US Legal, A4, A5, B5, A6, US Executive and business card.
    private static let paperSizes = [0, 3, 4, 1, 5, 2, 13, 10, 53]
    private static let pixelUnits = 5
    private static let onePassDuplex = 1

    static var dictionary: NSDictionary {
        let resolutions = Resolution.allCases.map(\.rawValue)
        let bitDepths = [1, 8]
        let colorModes = ColorMode.allCases.map(\.rawValue)
        return [
            "supportsProgressNotificationsWithScanData": 1,
            "functionalUnits": [
                "availableFunctionalUnitTypes": [documentFeeder],
                "selectedFunctionalUnitType": documentFeeder,
            ],
            "CAP_AUTOFEED": value(1),
            "CAP_FEEDERENABLED": value(1),
            "CAP_DUPLEX": value(onePassDuplex),
            "CAP_DUPLEXENABLED": value(0),
            "ICAP_BITDEPTH": choice(of: bitDepths, selected: 8),
            "ICAP_PIXELTYPE": choice(of: colorModes, selected: ColorMode.color.rawValue),
            "ICAP_UNITS": choice(of: [pixelUnits], selected: pixelUnits),
            "ICAP_SUPPORTEDSIZES": choice(of: paperSizes, selected: 0),
            "ICAP_PHYSICALWIDTH": value(RawStrip.sensorPixels),
            "ICAP_PHYSICALHEIGHT": value(ScanWindow.maxLengthInInches * ScanWindow.pixelResolution),
            "ICAP_XNATIVERESOLUTION": value(ScanWindow.pixelResolution),
            "ICAP_YNATIVERESOLUTION": value(ScanWindow.pixelResolution),
            "ICAP_XRESOLUTION": choice(of: resolutions, selected: Resolution.standard.rawValue),
            "ICAP_YRESOLUTION": choice(of: resolutions, selected: Resolution.standard.rawValue),
        ]
    }

    private static func value(_ value: Int) -> NSDictionary {
        ["type": "TWON_ONEVALUE", "value": value]
    }

    private static func choice(of values: [Int], selected: Int) -> NSDictionary {
        let index = values.firstIndex(of: selected) ?? 0
        return ["type": "TWON_ENUMERATION", "value": values, "current": index, "default": index]
    }
}
