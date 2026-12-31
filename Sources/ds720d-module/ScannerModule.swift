import DS720D
import Foundation
import ICADevices
import os

/// One scanner as Image Capture sees it. All scanner access happens on `queue`.
final class ScannerModule: @unchecked Sendable {
    private enum Failure: Error {
        case notConfigured
        case feeder(ScanClient.Problem)
    }

    static let name = "Brother DS-720D"

    private let queue = DispatchQueue(label: "ds720d-mac-driver.scanner")
    private let connection = ScannerConnection()
    private var parameters: NSDictionary?

    func describe(_ info: inout ScannerObjectInfo) {
        info.icaObjectInfo.objectType = OSType(kICADevice)
        info.icaObjectInfo.objectSubtype = OSType(kICADeviceScanner)
        info.thumbnailSize = 1
        withUnsafeMutableBytes(of: &info.name) { field in
            field.copyBytes(from: Self.name.utf8.prefix(field.count - 1))
        }
    }

    /// Connects in the background, so that the app does not wait and the first scan starts sooner.
    func openSession() {
        queue.async { [self] in _ = try? connection.paperState() }
    }

    func closeSession() {
        queue.sync { connection.close() }
    }

    func setParameters(_ parameters: NSDictionary) {
        let area = (parameters["userScanArea"] as? NSArray)?.lastObject ?? parameters["userScanArea"]
        guard let area = area as? NSDictionary, area["selectedFunctionalUnitType"] == nil else { return }
        queue.sync { self.parameters = area.copy() as? NSDictionary }
    }

    func scan(notifying client: ScanClient) -> ICAError {
        queue.sync {
            do {
                guard let parameters else { throw Failure.notConfigured }
                let job = ScanJob(settings: try ScanSettings(parameters), client: client)
                try requirePaper()
                try connection.withScanner { try job.run(on: $0) }
                return ICAError(noErr)
            } catch {
                os_log("Scan failed: %{public}@", type: .error, String(describing: error))
                client.report(Self.problem(for: error))
                client.finishScan()
                return ICAError(kICADeviceInternalErr)
            }
        }
    }

    private func requirePaper() throws {
        switch try connection.paperState() {
        case .present: return
        case .absent: throw Failure.feeder(.emptyFeeder)
        case .jammed: throw Failure.feeder(.jam)
        case .coverOpen: throw Failure.feeder(.coverOpen)
        }
    }

    private static func problem(for error: any Error) -> ScanClient.Problem {
        switch error {
        case Failure.feeder(let problem): problem
        case is RelayClient.Failure, is ScannerChannel.Failure: .communication
        default: .scan
        }
    }
}
