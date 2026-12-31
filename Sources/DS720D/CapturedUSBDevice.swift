import Foundation
import IOKit
import IOUSBHost

/// Takes the scanner away from the macOS disk driver until `close()`. Requires root.
public final class CapturedUSBDevice: BulkPipes {
    public enum Failure: Error, Equatable {
        case notConnected
        case noConfiguration
        case noMassStorageInterface
        case missingBulkEndpoints
    }

    private static let massStorageClass: UInt8 = 0x08
    private static let bulkOnlyProtocol: UInt8 = 0x50
    private static let transferTypeMask: UInt8 = 0x03
    private static let bulkTransferType: UInt8 = 0x02
    private static let directionInBit: UInt8 = 0x80
    private static let timeout: TimeInterval = 5
    /// `kUSBHostReturnPipeStalled`, a macro Swift cannot import.
    private static let pipeStalled = IOReturn(bitPattern: 0xE000_5000)

    private let device: IOUSBHostDevice
    private let interface: IOUSBHostInterface
    private let input: IOUSBHostPipe
    private let output: IOUSBHostPipe

    public init() throws {
        let service = try Self.findDevice()
        defer { IOObjectRelease(service) }
        device = try IOUSBHostDevice(
            __ioService: service, options: .deviceCapture, queue: nil, interestHandler: nil)
        var openedInterface: IOUSBHostInterface?
        do {
            let configuration = try device.configurationDescriptor(with: 0).pointee
            try device.__configure(withValue: Int(configuration.bConfigurationValue), matchInterfaces: false)
            let opened = try Self.openMassStorageInterface(of: service)
            openedInterface = opened
            (input, output) = try Self.bulkPipes(of: opened)
            interface = opened
        } catch {
            openedInterface?.destroy()
            device.destroy()
            throw error
        }
    }

    /// Resets the scanner and lets macOS attach its own drivers again.
    public func close() {
        interface.destroy()
        device.destroy()
    }

    public func send(_ data: Data) throws {
        try transfer(NSMutableData(data: data), through: output)
    }

    public func receive(upTo length: Int) throws -> Data {
        let buffer = NSMutableData(length: length)!
        let received = try transfer(buffer, through: input)
        return Data(referencing: buffer).prefix(received)
    }

    public func clearReceiveStall() throws {
        try input.clearStall()
    }

    @discardableResult
    private func transfer(_ buffer: NSMutableData, through pipe: IOUSBHostPipe) throws -> Int {
        var transferred = 0
        do {
            try pipe.__sendIORequest(
                with: buffer, bytesTransferred: &transferred, completionTimeout: Self.timeout)
        } catch let error as NSError where IOReturn(truncatingIfNeeded: error.code) == Self.pipeStalled {
            throw BulkPipeError.stalled
        }
        return transferred
    }

    private static func findDevice() throws -> io_service_t {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, ScannerPresence.matching)
        guard service != IO_OBJECT_NULL else { throw Failure.notConnected }
        return service
    }

    private static func openMassStorageInterface(of device: io_service_t) throws -> IOUSBHostInterface {
        var children: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(device, kIOServicePlane, &children) == KERN_SUCCESS else {
            throw Failure.noMassStorageInterface
        }
        defer { IOObjectRelease(children) }
        while case let child = IOIteratorNext(children), child != IO_OBJECT_NULL {
            defer { IOObjectRelease(child) }
            guard IOObjectConformsTo(child, "IOUSBHostInterface") != 0 else { continue }
            let candidate = try IOUSBHostInterface(
                __ioService: child, options: [], queue: nil, interestHandler: nil)
            let descriptor = candidate.interfaceDescriptor.pointee
            if descriptor.bInterfaceClass == massStorageClass,
                descriptor.bInterfaceProtocol == bulkOnlyProtocol
            {
                return candidate
            }
            candidate.destroy()
        }
        throw Failure.noMassStorageInterface
    }

    private static func bulkPipes(
        of interface: IOUSBHostInterface
    ) throws -> (input: IOUSBHostPipe, output: IOUSBHostPipe) {
        var input: IOUSBHostPipe?
        var output: IOUSBHostPipe?
        var current: UnsafePointer<IOUSBDescriptorHeader>?
        while let endpoint = IOUSBGetNextEndpointDescriptor(
            interface.configurationDescriptor, interface.interfaceDescriptor, current)
        {
            current = UnsafeRawPointer(endpoint).assumingMemoryBound(to: IOUSBDescriptorHeader.self)
            guard endpoint.pointee.bmAttributes & transferTypeMask == bulkTransferType else { continue }
            let address = endpoint.pointee.bEndpointAddress
            let pipe = try interface.copyPipe(withAddress: Int(address))
            if address & directionInBit != 0 { input = pipe } else { output = pipe }
        }
        guard let input, let output else { throw Failure.missingBulkEndpoints }
        return (input, output)
    }
}
