import Foundation

struct HTTPRequest: Equatable {
    let method: String
    let path: String
    let body: Data

    private static let headerEnd = Data("\r\n\r\n".utf8)

    enum Parsed: Equatable {
        case incomplete
        case malformed
        case complete(HTTPRequest)
    }

    static func parse(_ data: Data) -> Parsed {
        guard let end = data.range(of: headerEnd) else { return .incomplete }
        let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let requestLine = lines[0].split(separator: " ")
        guard requestLine.count == 3 else { return .malformed }

        let lengthHeader = lines.dropFirst().first { $0.lowercased().hasPrefix("content-length:") }
        let length = lengthHeader.map {
            Int($0.drop { $0 != ":" }.dropFirst().trimmingCharacters(in: .whitespaces))
        }
        guard let bodyLength = length ?? 0, bodyLength >= 0 else { return .malformed }

        let body = data[end.upperBound...]
        guard body.count >= bodyLength else { return .incomplete }
        return .complete(
            HTTPRequest(
                method: String(requestLine[0]), path: String(requestLine[1]),
                body: Data(body.prefix(bodyLength))))
    }
}

struct HTTPResponse: Equatable {
    enum Status: Int {
        case ok = 200
        case created = 201
        case badRequest = 400
        case notFound = 404
        case conflict = 409
        case internalError = 500
        case unavailable = 503
    }

    let status: Status
    var headers: [String: String] = [:]
    var body = Data()

    static func xml(_ text: String) -> HTTPResponse {
        HTTPResponse(status: .ok, headers: ["Content-Type": "text/xml"], body: Data(text.utf8))
    }

    var serialized: Data {
        var head = "HTTP/1.1 \(status.rawValue) \(status)\r\n"
        let fixed = ["Content-Length": String(body.count), "Connection": "close"]
        for (name, value) in headers.merging(fixed, uniquingKeysWith: { $1 }).sorted(by: { $0.key < $1.key })
        {
            head += "\(name): \(value)\r\n"
        }
        return Data((head + "\r\n").utf8) + body
    }
}
