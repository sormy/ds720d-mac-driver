import DS720D
import Foundation

@main
struct Probe {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        do {
            try probe()
        } catch {
            FileHandle.standardError.write(Data("Probe failed: \(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func probe() throws {
        let relay = try RelayProcess()
        defer { relay.stop() }

        let scanner = DocumentScanner(channel: try ScannerChannel(transport: relay.client))
        print("Scanner channel: OK")
        let identity = try scanner.identify()
        print("Scanner: \(identity.vendor) \(identity.product), firmware \(identity.revision)")
        print("Raw inquiry: \(identity.rawInquiry.map { String(format: "%02x", $0) }.joined())")
        print("Paper: \(try scanner.paperState())")
    }
}
