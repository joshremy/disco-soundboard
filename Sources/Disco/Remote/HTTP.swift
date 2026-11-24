import Foundation

/// Minimal HTTP/1.1 request — just enough for Companion, browsers and curl.
struct HTTPRequest {
    var method: String
    var target: String
    var path: String
    var pathComponents: [String]
    var query: [String: String]
    var headers: [String: String]
    var body: Data

    /// Parses a complete request from `data`. Returns nil if more bytes are needed.
    /// Throws for malformed requests.
    static func parse(_ data: Data) throws -> HTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEnd = data.range(of: separator) else {
            if data.count > 64 * 1024 { throw HTTPError.malformed }
            return nil
        }
        guard let head = String(data: data[data.startIndex..<headerEnd.lowerBound], encoding: .utf8) else {
            throw HTTPError.malformed
        }
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: true)
        guard requestLine.count >= 2 else { throw HTTPError.malformed }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }

        let bodyStart = headerEnd.upperBound
        let length = Int(headers["content-length"] ?? "0") ?? 0
        guard length >= 0, length <= 1_000_000 else { throw HTTPError.malformed }
        guard data.count - (bodyStart - data.startIndex) >= length else { return nil }
        let body = data[bodyStart..<(bodyStart + length)]

        let target = String(requestLine[1])
        let components = URLComponents(string: "http://disco.local" + (target.hasPrefix("/") ? target : "/" + target))
        let path = components?.path ?? "/"
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] { query[item.name.lowercased()] = item.value ?? "" }

        return HTTPRequest(method: String(requestLine[0]).uppercased(),
                           target: target,
                           path: path,
                           pathComponents: path.split(separator: "/").map(String.init),
                           query: query,
                           headers: headers,
                           body: Data(body))
    }
}

enum HTTPError: Error { case malformed }

struct HTTPResponse {
    var status: Int
    var contentType: String
    var body: Data
    /// API answers must never be cached; fonts and icons can be.
    var cacheControl = "no-store"
    /// Any other headers, e.g. Content-Disposition for downloads.
    var extraHeaders: [(String, String)] = []

    static func json(_ object: Any, status: Int = 200) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]))
            ?? Data("{}".utf8)
        return HTTPResponse(status: status, contentType: "application/json; charset=utf-8", body: data + Data("\n".utf8))
    }

    static func error(_ message: String, status: Int) -> HTTPResponse {
        json(["ok": false, "error": message], status: status)
    }

    static func html(_ page: String) -> HTTPResponse {
        HTTPResponse(status: 200, contentType: "text/html; charset=utf-8", body: Data(page.utf8))
    }

    static let noContent = HTTPResponse(status: 204, contentType: "text/plain", body: Data())

    /// A static asset (font, image) that browsers may keep for a day.
    static func asset(_ data: Data, type: String) -> HTTPResponse {
        HTTPResponse(status: 200, contentType: type, body: data, cacheControl: "public, max-age=86400")
    }

    /// A file the browser saves (e.g. the Companion module).
    static func download(_ data: Data, type: String, filename: String) -> HTTPResponse {
        var response = HTTPResponse(status: 200, contentType: type, body: data)
        response.extraHeaders = [("Content-Disposition", "attachment; filename=\"\(filename)\"")]
        return response
    }

    func serialized(keepAlive: Bool = false) -> Data {
        var head = "HTTP/1.1 \(status) \(HTTPResponse.reason(status))\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: \(cacheControl)\r\n"
        head += "Access-Control-Allow-Origin: *\r\n"
        head += "Access-Control-Allow-Methods: GET, POST, PUT, OPTIONS\r\n"
        head += "Access-Control-Allow-Headers: Content-Type\r\n"
        for (name, value) in extraHeaders { head += "\(name): \(value)\r\n" }
        head += "Server: Disco\r\n"
        head += keepAlive ? "Connection: keep-alive\r\n" : "Connection: close\r\n"
        head += "\r\n"
        return Data(head.utf8) + body
    }

    static func reason(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 204: return "No Content"
        case 400: return "Bad Request"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 500: return "Internal Server Error"
        default: return "Status"
        }
    }
}
