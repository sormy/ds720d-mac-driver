import Foundation
import ICADevices

/// Reports scan events to the app that is scanning.
struct ScanClient {
    /// Names of messages that macOS translates.
    enum Problem: String {
        case emptyFeeder = "kICAErrStrDFEmptyErr"
        case jam = "kICAErrStrDFPaperErr"
        case coverOpen = "kICAErrStrDFSetupErr"
        case communication = "kICAErrStrScannerComErr"
        case scan = "kICAErrStrScanErr"
    }

    let device: ICAObject

    /// Returns false when the user cancelled.
    func sendRows(_ rows: Data, startingAt row: Int, of height: Int, settings: ScanSettings) -> Bool {
        let rowCount = UInt32(rows.count / settings.bytesPerRow)
        let width = UInt32(settings.pixelsPerRow)
        let bytesPerRow = UInt32(settings.bytesPerRow)
        var rows = rows
        return rows.withUnsafeMutableBytes { bytes in
            send(kICANotificationTypeScanProgressStatus, waitForReply: true) { notification in
                switch settings.destination {
                case .strips:
                    ICDAddBandInfoToNotificationDictionary(
                        notification, width, UInt32(height), UInt32(settings.colorMode.bitsPerPixel),
                        UInt32(settings.colorMode.bitsPerChannel), UInt32(settings.colorMode.channelCount), 0,
                        UInt32(settings.colorMode.rawValue), bytesPerRow, UInt32(row), rowCount,
                        UInt32(bytes.count), bytes.baseAddress)
                case .file:
                    ICDAddImageInfoToNotificationDictionary(
                        notification, width, UInt32(height), bytesPerRow, UInt32(row), rowCount, 0, nil)
                }
            } != OSStatus(userCanceledErr)
        }
    }

    func finishPage(savedAt url: URL?) {
        send(kICANotificationTypeScannerPageDone) { notification in
            guard let url else { return }
            (notification as NSMutableDictionary)[kICANotificationScannerDocumentNameKey as String] = url.path
        }
    }

    func finishScan() {
        send(kICANotificationTypeScannerScanDone)
    }

    func confirmCancellation() {
        send(kICANotificationTypeTransactionCanceled)
    }

    func report(_ problem: Problem) {
        send(kICANotificationTypeDeviceStatusError) { notification in
            (notification as NSMutableDictionary)[kICANotificationSubTypeKey as String] = problem.rawValue
        }
    }

    @discardableResult
    private func send(
        _ type: CFString, waitForReply: Bool = false, details: (CFMutableDictionary) -> Void = { _ in }
    ) -> OSStatus {
        let notification = NSMutableDictionary()
        notification[kICANotificationICAObjectKey as String] = device
        notification[kICANotificationTypeKey as String] = type
        details(notification)
        var block = ICASendNotificationPB()
        block.notificationDictionary = Unmanaged.passUnretained(notification)
        if waitForReply {
            ICDSendNotificationAndWaitForReply(&block)
        } else {
            ICDSendNotification(&block)
        }
        return withExtendedLifetime(notification) { OSStatus(bitPattern: block.replyCode) }
    }
}
