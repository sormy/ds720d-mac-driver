import Foundation
@preconcurrency import ICADevices

private let module = ScannerModule()

/// Connects the C functions that Image Capture calls to `ScannerModule`.
enum ModuleCallbacks {
    static func install() {
        var callbacks = ICD_scanner_callback_functions()
        callbacks.f_ICD_ScannerOpenUSBDevice = { _, info in
            guard let info else { return ICAError(paramErr) }
            module.describe(&info.pointee)
            return ICAError(noErr)
        }
        callbacks.f_ICD_ScannerCloseDevice = { _ in
            module.closeSession()
            return ICAError(noErr)
        }
        callbacks.f_ICD_ScannerPeriodicTask = { _ in ICAError(noErr) }
        callbacks.f_ICD_ScannerCleanup = { _ in ICAError(noErr) }
        callbacks.f_ICD_ScannerGetObjectInfo = { _, _, _ in
            ICAError(kICAIndexOutOfRangeErr)
        }
        callbacks.f_ICD_ScannerSendMessage = { _, _, _ in ICAError(noErr) }
        callbacks.f_ICD_ScannerAddPropertiesToCFDictionary = { _, properties in
            guard let properties else { return ICAError(paramErr) }
            (properties as NSMutableDictionary)[kICAUserAssignedDeviceNameKey as String] =
                ScannerModule.name
            return ICAError(noErr)
        }
        callbacks.f_ICD_ScannerOpenSession = { _, _ in
            module.openSession()
            return ICAError(noErr)
        }
        callbacks.f_ICD_ScannerCloseSession = { _, _ in
            module.closeSession()
            return ICAError(noErr)
        }
        callbacks.f_ICD_ScannerStatus = { _, _ in ICAError(noErr) }
        callbacks.f_ICD_ScannerGetParameters = { _, block in
            guard let parameters = block?.pointee.theDict?.takeUnretainedValue() else {
                return ICAError(paramErr)
            }
            (parameters as NSMutableDictionary)["device"] = ScannerCapabilities.dictionary
            return ICAError(noErr)
        }
        callbacks.f_ICD_ScannerSetParameters = { _, block in
            guard let parameters = block?.pointee.theDict?.takeUnretainedValue() else {
                return ICAError(paramErr)
            }
            module.setParameters(parameters as NSDictionary)
            return ICAError(noErr)
        }
        callbacks.f_ICD_ScannerStart = { info, _ in
            guard let info else { return ICAError(paramErr) }
            return module.scan(notifying: ScanClient(device: info.pointee.icaObject))
        }
        gICDScannerCallbackFunctions = callbacks
    }
}
