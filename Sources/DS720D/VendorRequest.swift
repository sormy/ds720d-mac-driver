import Foundation

/// The vendor SCSI command that tunnels scanner traffic through the scanner's fake USB disk.
enum VendorRequest: Equatable {
    enum Mailbox: UInt8 {
        case scanner = 0
        case status = 1
        case imageTransfer = 2
    }

    enum Session: UInt8 {
        case signature = 2
        case isFinished = 4
        case lock = 5
        case unlock = 6
    }

    case write(Data)
    case prepareRead(Mailbox, length: Int)
    case read(Mailbox, length: Int)
    case readMemory(address: UInt32, length: Int)
    case session(Session)

    private static let opcode: UInt8 = 0xC5
    private static let readMemoryOpcode: UInt8 = 0xC3
    private static let marker: UInt8 = 0x07
    private static let dataGroup: UInt8 = 0x02
    private static let sessionGroup: UInt8 = 0xFF
    private static let signatureLength = 4
    static let sessionReplyLength = 16

    var scsiRequest: SCSIRequest {
        switch self {
        case .write(let data):
            Self.request(Self.dataGroup, 3, Mailbox.scanner.rawValue, .send(data), data.count)
        case .prepareRead(let mailbox, let length):
            Self.request(Self.dataGroup, 1, mailbox.rawValue, .receive(length), length)
        case .read(let mailbox, let length):
            Self.request(Self.dataGroup, 2, mailbox.rawValue, .receive(length), length)
        case .readMemory(let address, let length):
            Self.request(
                opcode: Self.readMemoryOpcode, address: address, length: length, operation: [],
                transfer: .receive(length))
        case .session(let session):
            Self.sessionRequest(session)
        }
    }

    /// Firmware updates use the same opcode with other mailboxes, so only known requests pass.
    static func isAllowed(_ request: SCSIRequest) -> Bool {
        let allowed: [VendorRequest]
        switch request.transfer {
        case .send(let data):
            allowed = [.write(data)]
        case .receive(let length):
            allowed =
                [Mailbox.scanner, .status, .imageTransfer].flatMap {
                    [.prepareRead($0, length: length), .read($0, length: length)]
                } + [Session.signature, .isFinished, .lock, .unlock].map(VendorRequest.session)
                + [.readMemory(address: request.commandBlock.bigEndianUInt32(at: 2), length: length)]
        }
        return allowed.contains { $0.scsiRequest == request }
    }

    private static func sessionRequest(_ session: Session) -> SCSIRequest {
        let length = session == .signature ? signatureLength : sessionReplyLength
        return request(sessionGroup, session.rawValue, 0, .receive(length), length)
    }

    private static func request(
        _ group: UInt8, _ stage: UInt8, _ mailbox: UInt8, _ transfer: SCSIRequest.Transfer, _ length: Int
    ) -> SCSIRequest {
        request(
            opcode: opcode, address: 0, length: length, operation: [group, stage, mailbox],
            transfer: transfer)
    }

    private static func request(
        opcode: UInt8, address: UInt32, length: Int, operation: [UInt8], transfer: SCSIRequest.Transfer
    ) -> SCSIRequest {
        var block = Data([opcode, marker])
        block.append(bigEndian: address)
        block.append(bigEndian: UInt32(length))
        return SCSIRequest(commandBlock: [UInt8](block) + operation, transfer: transfer)
    }
}
