import Foundation
import IOKit

/// The scanner in the I/O Registry.
enum ScannerService {
    private static let vendorID = 0x04F9
    private static let productID = 0x60E2

    /// The caller releases the service.
    static func find() -> io_service_t? {
        let matching = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
        matching["idVendor"] = vendorID
        matching["idProduct"] = productID
        let service = IOServiceGetMatchingService(mach_port_t(MACH_PORT_NULL), matching)
        return service == IO_OBJECT_NULL ? nil : service
    }
}
