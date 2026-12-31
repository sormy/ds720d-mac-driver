import Foundation

/// Runs the installed root relay, which holds the scanner until `stop()`.
public final class RelayProcess {
    private static let installedPath = "/Library/PrivilegedHelperTools/ds720d-relay"

    public let client: RelayClient
    private let process = Process()
    private let requests = Pipe()

    public init() throws {
        let replies = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = ["-n", Self.installedPath]
        process.standardInput = requests
        process.standardOutput = replies
        client = RelayClient(input: replies.fileHandleForReading, output: requests.fileHandleForWriting)
        try process.run()
    }

    /// The relay exits on its own; the next one waits until it has released the scanner.
    public func stop() {
        try? requests.fileHandleForWriting.close()
    }
}
