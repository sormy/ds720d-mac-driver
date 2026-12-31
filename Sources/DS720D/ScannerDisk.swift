import Foundation
import IOKit

/// The empty disk that macOS mounts while no driver holds the scanner.
public enum ScannerDisk {
    /// Taking the scanner while the disk is mounted makes macOS warn that it was not ejected.
    public static func unmount() throws {
        guard let name = deviceName() else { return }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/sbin/diskutil")
        process.arguments = ["unmountDisk", name]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
    }

    private static func deviceName() -> String? {
        let scanner = IOServiceGetMatchingService(kIOMainPortDefault, ScannerPresence.matching)
        guard scanner != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(scanner) }
        return IORegistryEntrySearchCFProperty(
            scanner, kIOServicePlane, "BSD Name" as CFString, kCFAllocatorDefault,
            IOOptionBits(kIORegistryIterateRecursively)) as? String
    }
}
