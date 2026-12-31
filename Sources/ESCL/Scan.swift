import Foundation

public enum ColorMode: String, CaseIterable, Sendable {
    case blackAndWhite = "BlackAndWhite1"
    case grayscale = "Grayscale8"
    case color = "RGB24"
}

/// Distances are in 1/300 inch.
public struct ScanArea: Equatable, Sendable {
    public static let unitsPerInch = 300

    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// The same area seen from the back of the sheet.
    public func mirrored(sheetWidth: Int) -> ScanArea {
        ScanArea(x: max(sheetWidth - x - width, 0), y: y, width: width, height: height)
    }
}

public struct ScanSettings: Equatable, Sendable {
    public var area: ScanArea
    public var resolution: Int
    public var colorMode: ColorMode
    public var isDuplex: Bool

    public init(area: ScanArea, resolution: Int, colorMode: ColorMode, isDuplex: Bool) {
        self.area = area
        self.resolution = resolution
        self.colorMode = colorMode
        self.isDuplex = isDuplex
    }
}

/// Rows are packed: 1 bit per pixel (set is black), 8-bit gray or 24-bit RGB.
public struct PageImage: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let resolution: Int
    public let colorMode: ColorMode
    public let pixels: Data

    public init(width: Int, height: Int, resolution: Int, colorMode: ColorMode, pixels: Data) {
        self.width = width
        self.height = height
        self.resolution = resolution
        self.colorMode = colorMode
        self.pixels = pixels
    }
}

public struct ScannerDescription: Sendable {
    public let name: String
    public let serialNumber: String
    public let maxArea: ScanArea
    public let maxDuplexHeight: Int
    public let resolutions: [Int]
    public let id: UUID

    public init(
        name: String, serialNumber: String, maxArea: ScanArea, maxDuplexHeight: Int, resolutions: [Int],
        id: UUID
    ) {
        self.name = name
        self.serialNumber = serialNumber
        self.maxArea = maxArea
        self.maxDuplexHeight = maxDuplexHeight
        self.resolutions = resolutions
        self.id = id
    }
}

public enum FeederState: String, Sendable {
    case empty = "ScannerAdfEmpty"
    case loaded = "ScannerAdfLoaded"
    case jammed = "ScannerAdfJam"
    case coverOpen = "ScannerAdfHatchOpen"
}

public protocol DocumentFeeder: Sendable {
    func state() async throws -> FeederState
    /// Scans one sheet and returns its pages, front first.
    func scanSheet(_ settings: ScanSettings) async throws -> [PageImage]
}
