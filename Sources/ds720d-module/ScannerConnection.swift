import DS720D
import Foundation

/// Opens the scanner when it is needed, and reopens it after a failure.
final class ScannerConnection {
    /// Releasing the scanner resets it, and opening it during a reset fails or hangs.
    private static let resetDuration: TimeInterval = 2

    private var current: (relay: RelayProcess, scanner: DocumentScanner)?

    /// The first request after sleep or a lost connection fails, so it is repeated on a new connection.
    func paperState() throws -> PaperState {
        do {
            return try withScanner { try $0.paperState() }
        } catch {
            return try withScanner { try $0.paperState() }
        }
    }

    func withScanner<Result>(_ body: (DocumentScanner) throws -> Result) throws -> Result {
        let scanner = try current?.scanner ?? open()
        do {
            return try body(scanner)
        } catch {
            close()
            throw error
        }
    }

    func close() {
        current?.relay.stop()
        current = nil
    }

    private func open() throws -> DocumentScanner {
        Thread.sleep(forTimeInterval: Self.resetDuration)
        try ScannerDisk.unmount()
        let relay = try RelayProcess()
        do {
            let scanner = DocumentScanner(channel: try ScannerChannel(transport: relay.client))
            current = (relay, scanner)
            return scanner
        } catch {
            relay.stop()
            throw error
        }
    }
}
