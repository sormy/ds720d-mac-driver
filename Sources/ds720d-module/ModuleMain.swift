import Foundation
import ICADevices

@main
enum ModuleMain {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        ModuleCallbacks.install()
        let arguments = UnsafeMutableRawPointer(CommandLine.unsafeArgv).assumingMemoryBound(
            to: UnsafePointer<CChar>?.self)
        exit(ICD_ScannerMain(CommandLine.argc, arguments))
    }
}
