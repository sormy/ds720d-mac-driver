import ESCL
import Foundation

/// The scanner's row in Printers & Scanners, which macOS stores as a print queue.
struct SettingsEntry {
    enum Failure: Error {
        case commandFailed(status: Int32)
    }

    let scanner: ScannerDescription

    var queueName: String {
        String(scanner.name.map { $0.isLetter || $0.isNumber ? $0 : "_" })
    }

    /// Same content as macOS writes when a scanner is added by hand.
    var definition: String {
        """
        *PPD-Adobe: "4.3"
        *FormatVersion: "4.3"
        *LanguageEncoding: ISOLatin1
        *LanguageVersion: English
        *FileVersion: "1.0"
        *PCFileName: "Scanner.ppd"
        *Manufacturer: "Scanner Printer Manufacturer"
        *Product: "(Scanner)"
        *ModelName: "\(scanner.name)"
        *ShortNickName: "\(scanner.name)"
        *NickName: "\(scanner.name)"
        *APScannerOnly: True
        *APScannerUUID: "\(scanner.id.uuidString)"
        *APPersistentIDString: "\(scanner.id.uuidString)"
        *APScannerModulePath: "/System/Library/Image Capture/Devices/AirScanScanner.app"
        *APICADriver: True
        *cupsLanguages: "en"

        """
    }

    func add() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(queueName).ppd")
        try Data(definition.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try manageQueue([
            "-p", queueName, "-D", scanner.name, "-L", scanner.name,
            "-v", "mdns://\(scanner.id.uuidString)", "-P", file.path, "-o", "printer-is-shared=false",
            "-E",
        ])
    }

    func remove() throws {
        try manageQueue(["-x", queueName])
    }

    private func manageQueue(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/sbin/lpadmin")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Failure.commandFailed(status: process.terminationStatus)
        }
    }
}
