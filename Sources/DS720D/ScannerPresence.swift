import Foundation
import IOKit

/// Watches whether the scanner is plugged in.
public struct ScannerPresence: Sendable {
    private static let vendorID = 0x04F9
    private static let productID = 0x60E2
    private static let checkInterval: Duration = .milliseconds(200)
    /// Opening the scanner resets it, which hides it for about 10 ms.
    private static let missesBeforeUnplugged = 3

    public let isConnected: @Sendable () -> Bool
    private let checkInterval: Duration

    public init() {
        self.init(checkInterval: Self.checkInterval) {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, Self.matching)
            guard service != IO_OBJECT_NULL else { return false }
            IOObjectRelease(service)
            return true
        }
    }

    init(checkInterval: Duration, isConnected: @escaping @Sendable () -> Bool) {
        self.checkInterval = checkInterval
        self.isConnected = isConnected
    }

    static var matching: NSMutableDictionary {
        let matching = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
        matching["idVendor"] = vendorID
        matching["idProduct"] = productID
        return matching
    }

    public func waitUntilConnected() async throws {
        while !isConnected() { try await Task.sleep(for: checkInterval) }
    }

    public func waitUntilUnplugged() async throws {
        var misses = 0
        while misses < Self.missesBeforeUnplugged {
            misses = isConnected() ? 0 : misses + 1
            try await Task.sleep(for: checkInterval)
        }
    }
}
