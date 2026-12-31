import DS720D
import ESCL
import Foundation

/// Keeps the scanner open between requests, and reopens it after a failure.
actor SheetFeeder: DocumentFeeder {
    private struct Connection {
        let relay: RelayProcess
        let scanner: DocumentScanner
    }

    /// Releasing the scanner resets it, and opening it during a reset fails or hangs.
    private static let resetDuration: TimeInterval = 2
    private static let connectionCheckInterval: Duration = .seconds(15)

    private let queue = DispatchSerialQueue(label: "ds720d-mac-driver.scanner")
    private let presence = ScannerPresence()
    private var connection: Connection?

    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// Reconnects after sleep or a lost connection, before an app needs the scanner.
    func keepConnected() async throws {
        while true {
            _ = try? state()
            try await Task.sleep(for: Self.connectionCheckInterval)
        }
    }

    func state() throws -> FeederState {
        switch try paperState() {
        case .absent: .empty
        case .present: .loaded
        case .jammed: .jammed
        case .coverOpen: .coverOpen
        }
    }

    /// The first request after sleep or a lost connection fails, so it is repeated on a new connection.
    private func paperState() throws -> PaperState {
        do {
            return try withScanner { try $0.paperState() }
        } catch {
            return try withScanner { try $0.paperState() }
        }
    }

    func scanSheet(_ settings: ScanSettings) throws -> [PageImage] {
        let lineResolution: ScanWindow.LineResolution =
            settings.resolution > ScanWindow.LineResolution.standard.rawValue ? .fine : .standard
        let window = ScanWindow(lineResolution: lineResolution, isDuplex: settings.isDuplex)
        let pages = try withScanner { try $0.scan(window) }
        var rearSettings = settings
        rearSettings.area = settings.area.mirrored(
            sheetWidth: ScanWindow.sensorPixels * ScanArea.unitsPerInch / ScanWindow.pixelResolution)
        return try zip(pages, [settings, rearSettings]).map { try PageRenderer(settings: $1).render($0) }
    }

    private func withScanner<Result>(_ body: (DocumentScanner) throws -> Result) throws -> Result {
        let connection = try connection ?? connect()
        do {
            return try body(connection.scanner)
        } catch {
            connection.relay.stop()
            self.connection = nil
            throw error
        }
    }

    private func connect() throws -> Connection {
        guard presence.isConnected() else { throw CapturedUSBDevice.Failure.notConnected }
        Thread.sleep(forTimeInterval: Self.resetDuration)
        try ScannerDisk.unmount()
        let relay = try RelayProcess()
        do {
            let scanner = DocumentScanner(channel: try ScannerChannel(transport: relay.client))
            let connection = Connection(relay: relay, scanner: scanner)
            self.connection = connection
            return connection
        } catch {
            relay.stop()
            throw error
        }
    }
}
