import Foundation

public protocol BulkPipes {
    func send(_ data: Data) throws
    /// Throws `BulkPipeError.stalled` when the device halts the endpoint.
    func receive(upTo length: Int) throws -> Data
    func clearReceiveStall() throws
}

public enum BulkPipeError: Error {
    case stalled
}
