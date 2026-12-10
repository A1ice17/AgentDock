import Foundation
import Network

/// 只监听 127.0.0.1 的极简 HTTP 服务，接收 hook 脚本 POST 过来的事件。
final class EventServer {
    static let port: UInt16 = 47321
    private static let maxBody = 8 * 1024 * 1024

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "agentdock.server")
    private let onEvent: ([String: Any], [String: String]) -> Void
    /// 权限请求：hook 挂着连接等结果，reply(nil) 表示交回终端处理。每个请求带一个 token。
    private let onDecide: ([String: Any], [String: String], UUID, @escaping @Sendable (Data?) -> Void) -> Void
    /// hook 在我们回答前就断开了：agent 那边已经自己处理了这个权限请求（用户在终端里点了）
    private let onDecideGone: (UUID) -> Void

    init(onEvent: @escaping ([String: Any], [String: String]) -> Void,
         onDecide: @escaping ([String: Any], [String: String], UUID, @escaping @Sendable (Data?) -> Void) -> Void,
         onDecideGone: @escaping (UUID) -> Void) {
        self.onEvent = onEvent
        self.onDecide = onDecide
        self.onDecideGone = onDecideGone
    }

    func start() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)
        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
        listener.stateUpdateHandler = { state in
            if case .failed(let error) = state {
                NSLog("AgentDock: listener failed: \(error)")
            }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if buffer.count > Self.maxBody || error != nil {
                conn.cancel(); return
            }
            if let request = Self.parse(buffer) {
                if request.method == "POST", request.path == "/decide",
                   let json = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] {
                    let once = Once()
                    let token = UUID()
                    self.onDecide(json, request.headers, token) { [weak self] body in
                        guard once.fire() else { return }
                        self?.queue.async { self?.respond(conn, body: body) }
                    }
                    self.watchClose(conn) { [weak self] in
                        guard once.fire() else { return }
                        conn.cancel()
                        self?.onDecideGone(token)
                    }
                    return
                }
                self.respond(conn, ok: request.path == "/event")
                if request.method == "POST", request.path == "/event",
                   let json = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] {
                    self.onEvent(json, request.headers)
                }
                return
            }
            if isComplete { conn.cancel(); return }
            self.receive(conn, buffer: buffer)
        }
    }

    /// 请求已经收完，hook 不会再发东西；再收到「结束」或出错，就是对方断开了
    private func watchClose(_ conn: NWConnection, gone: @escaping () -> Void) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] _, _, isComplete, error in
            if isComplete || error != nil { gone() } else { self?.watchClose(conn, gone: gone) }
        }
    }

    private func respond(_ conn: NWConnection, ok: Bool) {
        let status = ok ? "204 No Content" : "404 Not Found"
        let response = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        conn.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
    }

    private func respond(_ conn: NWConnection, body: Data?) {
        guard let body, !body.isEmpty else { respond(conn, ok: true); return }
        var data = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        data.append(body)
        conn.send(content: data, completion: .contentProcessed { _ in conn.cancel() })
    }

    private struct Request {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    /// 请求还没收完时返回 nil。
    private static func parse(_ data: Data) -> Request? {
        guard let sep = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        guard let head = String(data: data[..<sep.lowerBound], encoding: .utf8) else { return nil }
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            headers[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = sep.upperBound
        guard data.count - bodyStart >= length else { return nil }
        return Request(method: String(requestLine[0]), path: String(requestLine[1]), headers: headers,
                       body: data.subdata(in: bodyStart..<(bodyStart + length)))
    }
}

/// 保证回调只执行一次（批准 / 超时 / 交回终端可能同时发生）
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func fire() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
