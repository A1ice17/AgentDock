import Foundation

// Cursor / GitHub Copilot CLI / OpenCode 的接入。
// 原则同其他几家：只增删我们自己的条目或文件，改共用文件前先备份。

private var home: URL { FileManager.default.homeDirectoryForCurrentUser }

private func isExecutable(_ names: [String]) -> Bool {
    let dirs = ["/opt/homebrew/bin", "/usr/local/bin", home.appendingPathComponent(".local/bin").path,
                home.appendingPathComponent(".npm-global/bin").path, home.appendingPathComponent(".opencode/bin").path]
    return names.contains { n in dirs.contains { FileManager.default.isExecutableFile(atPath: $0 + "/" + n) } }
}

private func writeJSON(_ obj: [String: Any], to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    try data.write(to: url, options: .atomic)
}

// MARK: - Cursor：~/.cursor/hooks.json  {"version": 1, "hooks": {事件: [{"command": ..., "timeout": 秒}]}}

enum CursorHooks {
    static var url: URL { home.appendingPathComponent(".cursor/hooks.json") }

    /// 只看 app 和命令行，不看 ~/.cursor：基于 Cursor 的其他 app（比如 Grok Bot）也会建这个目录
    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: "/Applications/Cursor.app")
            || FileManager.default.fileExists(atPath: home.appendingPathComponent("Applications/Cursor.app").path)
            || isExecutable(["cursor-agent", "cursor"])
    }

    static var summary: String {
        """
        1. 先备份 \(url.path)（没有就新建）
        2. 在里面添加 \(AgentKind.cursor.events.count) 个 hook，把会话事件转发给本机的 AgentDock（不联网）
        3. 写入转发脚本 \(HookInstaller.hookScriptURL.path)
        不会用到「执行前」的 hook，所以不影响 Cursor 的任何批准流程。你已有的其他 hook 不会改动。
        对 Cursor 编辑器和 cursor-agent 命令行都生效，只对新开的对话生效。
        """
    }

    static var isConnected: Bool {
        guard let hooks = (try? JSONHooks.read(url))?["hooks"] as? [String: Any] else { return false }
        return AgentKind.cursor.events.allSatisfy { event in
            ((hooks[event] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String)?.contains(HookInstaller.mark) == true }
        }
    }

    static func connect(events: [String], command: String) throws -> URL? {
        try update(events: events, command: command)
    }

    static func disconnect() throws -> URL? {
        try update(events: [], command: nil)
    }

    private static func update(events: [String], command: String?) throws -> URL? {
        var settings = try JSONHooks.read(url)
        var hooks: [String: Any] = [:]
        for (event, value) in settings["hooks"] as? [String: Any] ?? [:] {
            guard let list = value as? [[String: Any]] else { hooks[event] = value; continue }
            let kept = list.filter { ($0["command"] as? String)?.contains(HookInstaller.mark) != true }
            if !kept.isEmpty { hooks[event] = kept }
        }
        if let command {
            for event in events {
                hooks[event] = ((hooks[event] as? [[String: Any]]) ?? []) + [["command": command, "timeout": 5]]
            }
        }
        let backup = try HookInstaller.backup(url)
        if hooks.isEmpty {
            settings.removeValue(forKey: "hooks")
            // 文件里只剩版本号：本来就是我们建的，删掉
            if settings.keys.allSatisfy({ $0 == "version" }) {
                try? FileManager.default.removeItem(at: url)
                return backup
            }
        } else {
            settings["hooks"] = hooks
        }
        if settings["version"] == nil { settings["version"] = 1 }
        try writeJSON(settings, to: url)
        return backup
    }
}

// MARK: - GitHub Copilot CLI：~/.copilot/hooks/agentdock.json（我们自己的文件，断开时整个删掉）
// 事件名用大驼峰（SessionStart…）时，Copilot 发来的数据字段和 Claude Code 一致（session_id / tool_name / tool_input）。

enum CopilotHooks {
    static var home: URL {
        ProcessInfo.processInfo.environment["COPILOT_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".copilot")
    }

    static var url: URL { home.appendingPathComponent("hooks/agentdock.json") }

    static var summary: String {
        """
        1. 新建 \(url.path)，里面是 \(AgentKind.copilot.events.count) 个 hook，把会话事件转发给本机的 AgentDock（不联网）
        2. 写入转发脚本 \(HookInstaller.hookScriptURL.path)
        这是 AgentDock 自己的文件，不改你已有的任何配置；断开时整个删掉。只对新开的 Copilot CLI 会话生效。
        """
    }

    static func connect(events: [String], command: String) throws {
        var hooks: [String: Any] = [:]
        for event in events {
            var entry: [String: Any] = ["type": "command", "bash": command, "timeoutSec": 5]
            if event == "PreToolUse" || event == "PostToolUse" { entry["matcher"] = "*" }
            hooks[event] = [entry]
        }
        try writeJSON(["version": 1, "hooks": hooks], to: url)
    }
}

// MARK: - OpenCode：全局插件 ~/.config/opencode/plugins/agentdock.js（我们自己的文件）
// OpenCode 没有命令式 hook，插件在它的进程里直接把事件转成 Claude Code 的格式发给 AgentDock。

enum OpenCodePlugin {
    static var configDir: URL {
        let base = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config")
        return base.appendingPathComponent("opencode")
    }

    static var url: URL { configDir.appendingPathComponent("plugins/agentdock.js") }
    static var configURL: URL { configDir.appendingPathComponent("opencode.json") }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: configDir.path) || isExecutable(["opencode"])
    }

    static var summary: String {
        """
        1. 新建插件 \(url.path)，OpenCode 启动时会自动加载
        2. 插件把会话事件（你发的消息、用了什么工具、完成、等你批准）转发给本机的 AgentDock（不联网）
        这是 AgentDock 自己的文件，不改你已有的任何配置；断开时整个删掉。只对新启动的 OpenCode 生效。
        """
    }

    static func install() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try source.write(to: url, atomically: true, encoding: .utf8)
    }

    /// 启动时：插件已存在但是旧版本，就更新
    static func refreshIfInstalled() {
        guard let current = try? String(contentsOf: url, encoding: .utf8), current != source else { return }
        try? install()
    }

    static let source = """
    // AgentDock：把 OpenCode 的会话动态发给本机的 AgentDock（只连 127.0.0.1，不联网）。
    // 由 AgentDock 自动生成；在 AgentDock 里断开时会删除这个文件。
    const ENDPOINT = "http://127.0.0.1:47321/event"
    const TERM = process.env.__CFBundleIdentifier || process.env.TERM_PROGRAM || ""

    function send(body) {
      if (!body.session_id) return
      fetch(ENDPOINT, {
        method: "POST",
        headers: { "Content-Type": "application/json", "X-AgentDock-Agent": "opencode", "X-AgentDock-Term": TERM },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(1000),
      }).catch(() => {})
    }

    export const AgentDock = async ({ directory }) => {
      const ev = (name, sid, extra = {}) => send({ hook_event_name: name, session_id: sid, cwd: directory, ...extra })
      return {
        "chat.message": async (input, output) => {
          const text = (output?.parts || [])
            .filter((p) => p.type === "text" && !p.synthetic)
            .map((p) => p.text)
            .join("\\n")
          if (text) ev("UserPromptSubmit", input.sessionID, { prompt: text })
        },
        "tool.execute.before": async (input, output) => {
          ev("PreToolUse", input.sessionID, { tool_name: input.tool, tool_input: output?.args || {} })
        },
        "tool.execute.after": async (input) => {
          ev("PostToolUse", input.sessionID, { tool_name: input.tool, tool_input: input.args || {} })
        },
        event: async ({ event }) => {
          const p = event.properties || {}
          switch (event.type) {
            case "session.created": ev("SessionStart", p.info?.id); break
            case "session.idle": ev("Stop", p.sessionID); break
            case "session.error": ev("Stop", p.sessionID); break
            case "session.deleted": ev("SessionEnd", p.info?.id); break
            case "permission.updated":
            case "permission.asked":
              ev("Notification", p.sessionID, { message: "需要你批准：" + (p.title || p.type || ""), notification_type: "permission_prompt" })
              break
            case "permission.replied": ev("PermissionResult", p.sessionID); break
          }
        },
      }
    }

    """
}
