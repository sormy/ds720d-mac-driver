import DS720D
import ESCL
import Foundation
import os

@main
struct Agent {
    private static let logger = Logger(subsystem: "ds720d-mac-driver", category: "Agent")
    private static let scanner = ScannerDescription(
        name: "Brother DS-720D", serialNumber: "DS-720D",
        maxArea: ScanArea(
            x: 0, y: 0, width: 2550, height: ScanWindow.maxLengthInInches * ScanArea.unitsPerInch),
        maxDuplexHeight: ScanWindow.maxDuplexLengthInInches * ScanArea.unitsPerInch,
        resolutions: ScanWindow.LineResolution.allCases.map(\.rawValue),
        id: UUID(uuid: (0xD5, 0x72, 0x0D, 0, 0, 0, 0x40, 0, 0x80, 0, 0x04, 0xF9, 0x60, 0xE2, 0, 1)))

    static func main() async throws {
        signal(SIGPIPE, SIG_IGN)
        let presence = ScannerPresence()
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await keepSettingsEntryUpToDate(presence) }
            group.addTask {
                while true {
                    try await presence.waitUntilConnected()
                    try await serve(whileConnected: presence)
                }
            }
            try await group.next()
        }
    }

    private static func keepSettingsEntryUpToDate(_ presence: ScannerPresence) async throws {
        let entry = SettingsEntry(scanner: scanner)
        if !presence.isConnected() { update { try entry.remove() } }
        while true {
            try await presence.waitUntilConnected()
            update { try entry.add() }
            try await presence.waitUntilUnplugged()
            update { try entry.remove() }
        }
    }

    /// Scanning works without the entry, so a failure must not stop the service.
    private static func update(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            logger.error("Cannot update Printers & Scanners: \(error, privacy: .public)")
        }
    }

    private static func serve(whileConnected presence: ScannerPresence) async throws {
        let feeder = SheetFeeder()
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await ScannerServer(scanner: scanner, feeder: feeder).run() }
            group.addTask { try await feeder.keepConnected() }
            group.addTask { try await presence.waitUntilUnplugged() }
            try await group.next()
            group.cancelAll()
        }
    }
}
