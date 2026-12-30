import Foundation
import Network

/// Tiny loopback-only HTTP/1.1 static file server for the bundled www/ folder.
///
/// The game is a set of ES modules. WKWebView will not load ES modules from
/// file:// URLs, and localStorage is only reliable on a real http origin, so
/// the app serves its own files from http://127.0.0.1:<port>/ instead.
/// It binds to the loopback address only and accepts GET and HEAD requests.
final class LocalServer {
    private let root: URL
    private let queue = DispatchQueue(label: "digitaltamers3d.local-server")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private(set) var port: UInt16 = 0

    private static let firstPort: UInt16 = 47473
    private static let lastPort: UInt16 = 47492

    init() {
        let base = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        root = base.appendingPathComponent("www", isDirectory: true).standardizedFileURL
    }

    /// Starts the server on the first free port in 47473...47492.
    /// The completion handler is called on the main queue with the chosen port,
    /// or nil if no port could be opened.
    func start(completion: @escaping (UInt16?) -> Void) {
        tryPort(LocalServer.firstPort, lastPort: LocalServer.lastPort, completion: completion)
    }

    func stop() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.listener?.cancel()
            self.listener = nil
            for (_, conn) in self.connections { conn.cancel() }
            self.connections.removeAll()
        }
    }

    // MARK: - Listener

    private func tryPort(_ candidate: UInt16, lastPort: UInt16, completion: @escaping (UInt16?) -> Void) {
        guard let nwPort = NWEndpoint.Port(rawValue: candidate) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host("127.0.0.1"), port: nwPort)

        let newListener: NWListener
        do {
            newListener = try NWListener(using: params)
        } catch {
            retryOrFail(candidate, lastPort: lastPort, completion: completion)
            return
        }

        // State updates are delivered on `queue`; `settled` is only touched there.
        var settled = false
        newListener.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            if settled { return }
            switch state {
            case .ready:
                settled = true
                self.listener = newListener
                self.port = candidate
                newListener.newConnectionHandler = { [weak self] conn in
                    self?.accept(conn)
                }
                DispatchQueue.main.async { completion(candidate) }
            case .failed, .waiting, .cancelled:
                settled = true
                newListener.newConnectionHandler = nil
                newListener.stateUpdateHandler = nil
                newListener.cancel()
                self.retryOrFail(candidate, lastPort: lastPort, completion: completion)
            default:
                break
            }
        }
        newListener.start(queue: queue)
    }

    private func retryOrFail(_ candidate: UInt16, lastPort: UInt16, completion: @escaping (UInt16?) -> Void) {
        if candidate < lastPort {
            tryPort(candidate + 1, lastPort: lastPort, completion: completion)
        } else {
            DispatchQueue.main.async { completion(nil) }
        }
    }

    // MARK: - Connections

    private func accept(_ conn: NWConnection) {
        connections[ObjectIdentifier(conn)] = conn
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.close(conn)
            default:
                break
            }
        }
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func close(_ conn: NWConnection) {
        connections.removeValue(forKey: ObjectIdentifier(conn))
        conn.cancel()
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self = self else { conn.cancel(); return }
            var buf = buffer
            if let data = data { buf.append(data) }
            let terminator = Data([13, 10, 13, 10]) // CRLF CRLF
            if let headEnd = buf.range(of: terminator) {
                let head = buf.subdata(in: 0..<headEnd.lowerBound)
                self.respond(conn, requestHead: head)
                return
            }
            if error != nil || isComplete || buf.count > 16 * 1024 {
                self.close(conn)
                return
            }
            self.receive(conn, buffer: buf)
        }
    }

    // MARK: - HTTP

    private func respond(_ conn: NWConnection, requestHead: Data) {
        let text = String(data: requestHead, encoding: .utf8) ?? String(data: requestHead, encoding: .isoLatin1) ?? ""
        let lines = text.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").components(separatedBy: " ")
        let method = parts.first ?? ""
        let isHead = method == "HEAD"
        guard parts.count >= 2, method == "GET" || isHead else {
            send(conn, status: "405 Method Not Allowed", contentType: "text/plain; charset=utf-8",
                 body: Data("Method Not Allowed".utf8), headOnly: isHead)
            return
        }

        var rawPath = parts[1]
        if let cut = rawPath.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            rawPath = String(rawPath[..<cut])
        }
        let decoded = rawPath.removingPercentEncoding ?? rawPath
        var rel = decoded
        while rel.hasPrefix("/") { rel.removeFirst() }
        if rel.isEmpty { rel = "index.html" }
        if rel.hasSuffix("/") { rel.append("index.html") }

        let target = root.appendingPathComponent(rel).standardizedFileURL
        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        let insideRoot = target.path == root.path || target.path.hasPrefix(rootPath)

        guard insideRoot,
              let attrs = try? FileManager.default.attributesOfItem(atPath: target.path),
              let type = attrs[.type] as? FileAttributeType, type == .typeRegular,
              let body = try? Data(contentsOf: target, options: [.mappedIfSafe]) else {
            send(conn, status: "404 Not Found", contentType: "text/plain; charset=utf-8",
                 body: Data("Not Found".utf8), headOnly: isHead)
            return
        }
        send(conn, status: "200 OK", contentType: LocalServer.mimeType(for: target.pathExtension.lowercased()),
             body: body, headOnly: isHead)
    }

    private func send(_ conn: NWConnection, status: String, contentType: String, body: Data, headOnly: Bool) {
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Cache-Control: no-store\r\n"
        header += "X-Content-Type-Options: nosniff\r\n"
        header += "Connection: close\r\n"
        header += "\r\n"
        var out = Data(header.utf8)
        if !headOnly { out.append(body) }
        conn.send(content: out, completion: .contentProcessed { [weak self] _ in
            self?.close(conn)
        })
    }

    private static func mimeType(for ext: String) -> String {
        switch ext {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "map": return "application/json; charset=utf-8"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "ico": return "image/x-icon"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "ttf": return "font/ttf"
        case "txt": return "text/plain; charset=utf-8"
        default: return "application/octet-stream"
        }
    }
}
