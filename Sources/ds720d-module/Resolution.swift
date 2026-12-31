import DS720D

/// Dots per inch of a finished page. The scanner has 300 and 600; the lower ones are averaged down.
enum Resolution: Int, CaseIterable {
    case small = 150
    case medium = 200
    case standard = 300
    case fine = 600

    var scanned: ScanWindow.LineResolution { self == .fine ? .fine : .standard }

    func rows(fromLines count: Int) -> Int { count * rawValue / scanned.rawValue }
    func lines(fromRows count: Int) -> Int { count * scanned.rawValue / rawValue }
    func pixels(fromColumns count: Int) -> Int { count * rawValue / ScanWindow.pixelResolution }
    func columns(fromPixels count: Int) -> Int { count * ScanWindow.pixelResolution / rawValue }
}
