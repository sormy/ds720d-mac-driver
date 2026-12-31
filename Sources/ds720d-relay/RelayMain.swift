import DS720D
import Foundation

@main
struct RelayMain {
    private static let lockPath = "/private/var/run/ds720d-relay.lock"
    private static let ownerOnly: mode_t = 0o600
    private static let startTimeoutInSeconds: UInt32 = 20

    static func main() {
        signal(SIGPIPE, SIG_IGN)
        do {
            let device = try withStartTimeout {
                try waitForPreviousRelay()
                return try CapturedUSBDevice()
            }
            defer { device.close() }
            try RelayServer(
                transport: BulkOnlyTransport(pipes: device), input: .standardInput, output: .standardOutput
            ).run()
        } catch {
            FileHandle.standardError.write(Data("ds720d-relay: \(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    /// Opening the scanner while it resets can hang forever, so the alarm ends the process instead.
    private static func withStartTimeout<Result>(_ start: () throws -> Result) rethrows -> Result {
        alarm(startTimeoutInSeconds)
        defer { alarm(0) }
        return try start()
    }

    /// The lock is held until this process exits.
    private static func waitForPreviousRelay() throws {
        let lock = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, ownerOnly)
        guard lock >= 0, flock(lock, LOCK_EX) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
