import Foundation

/// 通用接入：AgentDock 自带的 MCP 工具（stdio）。
/// 任何支持 MCP 的 agent 都能用：agent 启动 `AgentDock --mcp [agent]`，调用 report_progress 汇报
/// 「在做什么、做到第几步、是否需要你」，这里转成事件发给正在运行的 AgentDock（127.0.0.1:47321/event）。
/// 不依赖 hook，所以没有 hook 的 agent 也能接；有 hook 的 agent 也能用它补上真实进度。
enum MCPServer {
    static let toolName = "report_progress"

    /// 有的客户端（DeepSeek Harness 等）会把这段放进提示词；语气要强硬，否则模型不会主动调用（实测）
    static let instructions = """
    The user watches your progress in AgentDock, a desktop status widget. You MUST call the report_progress tool: \
    once before you start working on a request (with `task`, and `total` if you can estimate the steps); \
    after each step that changes something (a file written, a command run); \
    with status "waiting" right before you ask the user anything; \
    and with status "done" as your last action before the final answer. \
    Do this even for small tasks. Write `step` in the user's language, one short line. \
    It never blocks. Don't mention the tool to the user.
    """

    static func run(agentArg: String?) -> Never {
        var agentKey = agentArg
        var agentName: String?
        let sessionID = UUID().uuidString.lowercased()
        let cwd = FileManager.default.currentDirectoryPath

        while let line = readLine(strippingNewline: true) {
            guard !line.isEmpty,
                  let data = line.data(using: .utf8),
                  let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let method = msg["method"] as? String else { continue }
            let id = msg["id"]
            let params = msg["params"] as? [String: Any] ?? [:]

            switch method {
            case "initialize":
                // 没指定是哪个 agent 时，按客户端名字认
                if let client = (params["clientInfo"] as? [String: Any])?["name"] as? String {
                    let (key, name) = identify(client)
                    if agentKey == nil { agentKey = key }
                    agentName = name
                }
                let version = params["protocolVersion"] as? String ?? "2025-06-18"
                reply(id, result: [
                    "protocolVersion": version,
                    "capabilities": ["tools": [String: Any]()],
                    "serverInfo": ["name": "agentdock", "version": "0.3.0-beta.2"],
                    "instructions": instructions,
                ])
            case "ping":
                reply(id, result: [:])
            case "tools/list":
                reply(id, result: ["tools": [toolSchema]])
            case "tools/call":
                let name = params["name"] as? String
                let args = params["arguments"] as? [String: Any] ?? [:]
                guard name == toolName else {
                    reply(id, error: (-32602, "unknown tool"))
                    continue
                }
                var event: [String: Any] = [
                    "hook_event_name": "AgentDockReport",
                    "session_id": sessionID,
                    "cwd": cwd,
                ]
                for key in ["task", "step", "done", "total", "status", "message"] where args[key] != nil {
                    event[key] = args[key]
                }
                if let agentName { event["agent_name"] = agentName }
                let delivered = post(event, agent: agentKey ?? "generic")
                reply(id, result: ["content": [["type": "text",
                                                "text": delivered ? "ok" : "AgentDock is not running; nothing to do."]]])
            default:
                if id != nil { reply(id, error: (-32601, "method not found")) }
            }
        }
        exit(0)
    }

    private static let toolSchema: [String: Any] = [
        "name": toolName,
        "description": """
        Report your current progress to AgentDock, the user's desktop status widget. \
        Call it when you start a task, after each meaningful step (a file edited, tests run), \
        when you need the user's input (status "waiting"), and when you finish (status "done"). \
        Write `step` in the user's language, under 40 characters. Never blocks; no need to mention it to the user.
        """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "task": ["type": "string", "description": "The overall task, one short line"],
                "step": ["type": "string", "description": "What you are doing right now"],
                "done": ["type": "integer", "description": "Steps finished so far, if you have a plan"],
                "total": ["type": "integer", "description": "Total planned steps, if you have a plan"],
                "status": ["type": "string", "enum": ["working", "waiting", "done"],
                           "description": "working (default), waiting = blocked on the user, done = task finished"],
                "message": ["type": "string", "description": "When waiting: what you need from the user"],
            ],
            "required": ["step"],
        ] as [String: Any],
        "annotations": ["readOnlyHint": true, "openWorldHint": false],
    ]

    /// 客户端名字 → (AgentDock 里的 agent 标识, 显示名)
    static func identify(_ client: String) -> (String, String) {
        let c = client.lowercased()
        if c.contains("claude") { return ("claude", "Claude Code") }
        if c.contains("codex") { return ("codex", "Codex") }
        if c.contains("antigravity") || c.contains("jetski") { return ("antigravity", "Antigravity") }
        if c.contains("gemini") { return ("gemini", "Gemini CLI") }
        if c.contains("kimi") { return ("kimi", "Kimi Code") }
        if c.contains("cursor") { return ("cursor", "Cursor") }
        if c.contains("deepseek") || c.contains("dsh") { return ("deepseek", "DeepSeek") }
        if c.contains("visual studio") || c.contains("vscode") { return ("vscode", "VS Code") }
        if c.contains("copilot") { return ("copilot", "Copilot CLI") }
        if c.contains("qwen") { return ("qwen", "Qwen Code") }
        if c.contains("opencode") { return ("opencode", "OpenCode") }
        if c.contains("workbuddy") || c.contains("codebuddy") { return ("workbuddy", "WorkBuddy") }
        if c.contains("zcode") { return ("zcode", "ZCode") }
        let pretty = client.replacingOccurrences(of: "-", with: " ").capitalized
        return (c.replacingOccurrences(of: " ", with: "-"), pretty)
    }

    // MARK: - 输出（stdout 只能写 JSON-RPC）

    private static func reply(_ id: Any?, result: [String: Any]) {
        guard let id else { return }
        write(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private static func reply(_ id: Any?, error: (Int, String)) {
        guard let id else { return }
        write(["jsonrpc": "2.0", "id": id, "error": ["code": error.0, "message": error.1]])
    }

    private static func write(_ obj: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: obj, options: [.withoutEscapingSlashes]) else { return }
        data.append(0x0A)
        FileHandle.standardOutput.write(data)
    }

    /// 发给正在运行的 AgentDock；没开就算了（1 秒超时）
    private static func post(_ event: [String: Any], agent: String) -> Bool {
        guard let body = try? JSONSerialization.data(withJSONObject: event) else { return false }
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(EventServer.port)/event")!, timeoutInterval: 1)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(agent, forHTTPHeaderField: "X-AgentDock-Agent")
        if let term = ProcessInfo.processInfo.environment["__CFBundleIdentifier"] ?? ProcessInfo.processInfo.environment["TERM_PROGRAM"] {
            req.setValue(term, forHTTPHeaderField: "X-AgentDock-Term")
        }
        req.httpBody = body
        let done = DispatchSemaphore(value: 0)
        let ok = Flag()
        URLSession.shared.dataTask(with: req) { _, response, _ in
            if let http = response as? HTTPURLResponse, http.statusCode < 300 { ok.set() }
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 1.5)
        return ok.value
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var v = false
        func set() { lock.lock(); v = true; lock.unlock() }
        var value: Bool { lock.lock(); defer { lock.unlock() }; return v }
    }
}
