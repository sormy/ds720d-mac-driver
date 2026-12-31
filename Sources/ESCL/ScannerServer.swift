import Foundation
import Network
import dnssd
import os

/// Serves the scanner on the loopback interface and announces it to this Mac only.
public final class ScannerServer: Sendable {
    public enum Failure: Error {
        case bonjour(DNSServiceErrorType)
    }

    private static let maxRequestLength = 1 << 20
    private static let logger = Logger(subsystem: "ds720d-mac-driver", category: "eSCL")

    private let scanner: ScannerDescription
    private let service: ScanService

    public init(scanner: ScannerDescription, feeder: any DocumentFeeder) {
        self.scanner = scanner
        service = ScanService(scanner: scanner, feeder: feeder)
    }

    /// Runs until the listener fails or the task is cancelled.
    public func run() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [service] connection in
            connection.start(queue: .global())
            Task { await Self.serve(connection, with: service) }
        }

        let states = AsyncStream<NWListener.State> { continuation in
            listener.stateUpdateHandler = { continuation.yield($0) }
        }
        listener.start(queue: .global())
        defer { listener.cancel() }

        var announcement: BonjourAnnouncement?
        defer { announcement?.stop() }
        for await state in states {
            switch state {
            case .ready: announcement = try BonjourAnnouncement(scanner, port: listener.port!.rawValue)
            case .failed(let error): throw error
            default: break
            }
        }
    }

    private static func serve(_ connection: NWConnection, with service: ScanService) async {
        defer { connection.cancel() }
        var received = Data()
        while received.count < maxRequestLength {
            switch HTTPRequest.parse(received) {
            case .complete(let request):
                let response = await service.respond(to: request)
                logger.debug(
                    "\(request.method, privacy: .public) \(request.path, privacy: .public): \(response.status.rawValue)"
                )
                return await send(response, over: connection)
            case .malformed:
                return await send(HTTPResponse(status: .badRequest), over: connection)
            case .incomplete:
                guard let chunk = await receive(from: connection) else { return }
                received.append(chunk)
            }
        }
    }

    private static func receive(from connection: NWConnection) async -> Data? {
        await withCheckedContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: maxRequestLength) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
    }

    private static func send(_ response: HTTPResponse, over connection: NWConnection) async {
        await withCheckedContinuation { continuation in
            connection.send(
                content: response.serialized, contentContext: .finalMessage, isComplete: true,
                completion: .contentProcessed { _ in continuation.resume() })
        }
    }
}

private struct BonjourAnnouncement {
    private static let serviceType = "_uscan._tcp"
    private static let host = "localhost."

    private let reference: DNSServiceRef

    init(_ scanner: ScannerDescription, port: UInt16) throws {
        let record = NetService.data(fromTXTRecord: scanner.txtRecord)
        var reference: DNSServiceRef?
        let error = record.withUnsafeBytes {
            DNSServiceRegister(
                &reference, 0, kDNSServiceInterfaceIndexLocalOnly, scanner.name, Self.serviceType, nil,
                Self.host, port.bigEndian, UInt16($0.count), $0.baseAddress, nil, nil)
        }
        guard error == kDNSServiceErr_NoError, let reference else {
            throw ScannerServer.Failure.bonjour(error)
        }
        self.reference = reference
    }

    func stop() {
        DNSServiceRefDeallocate(reference)
    }
}

extension ScannerDescription {
    fileprivate var txtRecord: [String: Data] {
        [
            "txtvers": "1",
            "vers": "2.63",
            "rs": "eSCL",
            "ty": name,
            "pdl": DocumentFormat.allCases.map(\.rawValue).joined(separator: ","),
            "cs": "binary,grayscale,color",
            "is": "adf",
            "duplex": "T",
            "uuid": id.uuidString.lowercased(),
        ].mapValues { Data($0.utf8) }
    }
}
