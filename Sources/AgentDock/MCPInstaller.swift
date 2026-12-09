import AppKit
import Foundation

/// 通用接入（MCP）：把 AgentDock 的 report_progress 工具加进各家 agent 的 MCP 配置。
/// 和 hook 接入一样：只增删名为 agentdock 的条目，改文件前先备份。
enum MCPInstaller {
    static let serverName = "agentdock"

    /// agent 启动的命令：一个固定位置的小脚本，转去调用当前 AgentDock.app（app 挪了位置也只需重开一次 app）
    static var launcherURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agentdock/agentdock-mcp")
    }

    static var launcherScript: String {
        let exe = Bundle.main.executablePath ?? "/Applications/AgentDock.app/Contents/MacOS/AgentDock"
        return """
        #!/bin/bash
        # AgentDock 通用接入：MCP 工具 report_progress（stdio）。由 AgentDock 自动生成。
        exec "\(exe)" --mcp "$@"

        """
    }

    static func installLauncher() throws {
        try FileManager.default.createDirectory(at: launcherURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try launcherScript.write(to: launcherURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcherURL.path)
    }

    /// 启动时：脚本已存在就更新成当前 app 的路径
    static func refreshLauncherIfInstalled() {
        guard let current = try? String(contentsOf: launcherURL, encoding: .utf8), current != launcherScript else { return }
        try? installLauncher()
    }

    /// 给其他 agent（Cursor、VS Code…）手动粘贴用的配置
    static var genericSnippet: String {
        """
        {
          "mcpServers": {
            "agentdock": {
              "command": "\(launcherURL.path)",
              "args": []
            }
          }
        }
        """
    }

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    // MARK: - 每家的配置位置

    static func configURL(_ agent: AgentKind) -> URL {
        switch agent {
        case .claude: return home.appendingPathComponent(".claude.json")
        case .codex: return agent.codexHome.appendingPathComponent("config.toml")
        case .gemini: return home.appendingPathComponent(".gemini/settings.json")
        case .kimi:
            let dir = ProcessInfo.processInfo.environment["KIMI_CODE_HOME"].map { URL(fileURLWithPath: $0) }
                ?? home.appendingPathComponent(".kimi-code")
            return dir.appendingPathComponent("mcp.json")
        case .deepseek:
            return DeepSeekHarness.patchURL
        case .antigravity:
            return AntigravityPlugin.dir.appendingPathComponent("mcp_config.json")
        case .cursor: return home.appendingPathComponent(".cursor/mcp.json")
        case .copilot: return CopilotHooks.home.appendingPathComponent("mcp-config.json")
        case .qwen: return home.appendingPathComponent(".qwen/settings.json")
        case .opencode: return OpenCodePlugin.configURL
        case .workbuddy: return AgentKind.workbuddyHome.appendingPathComponent(".mcp.json")
        case .zcode: return ZCodeHooks.url
        }
    }

    static func summary(_ agent: AgentKind) -> String {
        var lines: [String] = []
        switch agent {
        case .claude:
            lines.append(L("1. 用 claude mcp add 在用户级配置（{0}）里加入 agentdock 工具", configURL(agent).path))
            lines.append(L("2. 在 ~/.claude/settings.json 里允许 report_progress 免确认（先备份）"))
        case .codex:
            lines.append(L("1. 先备份 {0}", configURL(agent).path))
            lines.append(L("2. 在末尾加一段 [mcp_servers.agentdock]"))
        case .gemini:
            lines.append(L("1. 先备份 {0}", configURL(agent).path))
            lines.append(L("2. 在 mcpServers 里加入 agentdock（设为信任，调用时不弹确认）"))
        case .kimi:
            lines.append(L("1. 先备份 {0}（没有就新建）", configURL(agent).path))
            lines.append(L("2. 在 mcpServers 里加入 agentdock"))
        case .deepseek:
            lines.append(L("1. 先备份 {0}", configURL(agent).path))
            lines.append(L("2. 在末尾插入一个 @deepseek-ai/dsh-mcp-client 条目（serverName: agentdock）"))
        case .antigravity:
            lines.append(L("1. 在 AgentDock 自己的 Antigravity 插件（{0}）里写入 mcp_config.json", AntigravityPlugin.dir.path))
        case .cursor, .copilot:
            lines.append(L("1. 先备份 {0}（没有就新建）", configURL(agent).path))
            lines.append(L("2. 在 mcpServers 里加入 agentdock"))
        case .qwen:
            lines.append(L("1. 先备份 {0}", configURL(agent).path))
            lines.append(L("2. 在 mcpServers 里加入 agentdock（设为信任，调用时不弹确认）"))
        case .opencode:
            lines.append(L("1. 先备份 {0}（没有就新建）", configURL(agent).path))
            lines.append(L("2. 在 mcp 里加入 agentdock（本地命令）"))
        case .workbuddy:
            lines.append(L("1. 先备份 {0}（没有就新建）", configURL(agent).path))
            lines.append(L("2. 在 mcpServers 里加入 agentdock"))
        case .zcode:
            lines.append(L("1. 先备份 {0}（没有就新建）", configURL(agent).path))
            lines.append(L("2. 在 mcp.servers 里加入 agentdock"))
        }
        if let rules = rulesURL(agent) {
            lines.append(L("{0}. 在 {1} 末尾加一段提醒它汇报进度（先备份）", lines.count + 1, rules.path))
        }
        lines.append(L("{0}. 写入启动脚本 {1}", lines.count + 1, launcherURL.path))
        lines.append(L("之后 {0} 会在做事时顺手汇报「在做什么、第几步 / 共几步」。只对新开的会话生效。", agent.displayName))
        return lines.joined(separator: "\n")
    }

    /// 只装工具的话，模型不一定会主动调用；在全局规则文件里加一句提醒
    /// DeepSeek Harness 没有全局规则文件，但会把 MCP 工具自带的说明放进提示词，所以不需要
    static func rulesURL(_ agent: AgentKind) -> URL? {
        switch agent {
        case .claude: return home.appendingPathComponent(".claude/CLAUDE.md")
        case .codex: return agent.codexHome.appendingPathComponent("AGENTS.md")
        case .gemini: return home.appendingPathComponent(".gemini/GEMINI.md")
        case .kimi: return configURL(agent).deletingLastPathComponent().appendingPathComponent("AGENTS.md")
        case .deepseek: return nil
        case .antigravity: return AntigravityPlugin.dir.appendingPathComponent("rules/AGENTS.md")
        case .copilot: return CopilotHooks.home.appendingPathComponent("copilot-instructions.md")
        case .qwen: return home.appendingPathComponent(".qwen/QWEN.md")
        // Cursor 的全局规则只能在设置界面里填；OpenCode 没有自己的 AGENTS.md 时会读 ~/.claude/CLAUDE.md，
        // 新建一个反而会让它不再读 CLAUDE.md。这两家靠 MCP 工具自带的说明。
        case .cursor, .opencode: return nil
        case .workbuddy: return AgentKind.workbuddyHome.appendingPathComponent("CODEBUDDY.md")
        // ZCode 的全局规则位置文档里没写，靠 MCP 工具自带的说明
        case .zcode: return nil
        }
    }

    static let rule = """
    ## AgentDock progress reporting (required)
    The user watches your progress in AgentDock. You MUST call the `\(MCPServer.toolName)` tool (MCP server `\(serverName)`):
    - once before you start working on a request (with `task`, and `total` if you can estimate the steps),
    - after each step that changes something (a file written, a command run),
    - with status "waiting" right before you ask the user anything,
    - with status "done" as your last action before the final answer.
    Do this even for small tasks. Write `step` in the user's language, one short line. Don't mention the tool to the user.

    """

    private static func setRule(_ agent: AgentKind, _ on: Bool) throws -> URL? {
        guard let url = rulesURL(agent) else { return nil }
        return try TOMLBlock.update(url, marker: "agentdock-mcp", block: on ? rule : nil, markdown: true)
    }

    // MARK: - 状态

    static func isConnected(_ agent: AgentKind) -> Bool {
        switch agent {
        case .deepseek:
            return DeepSeekHarness.mcpConnected
        case .opencode:
            let servers = (try? JSONHooks.read(configURL(agent)))?["mcp"] as? [String: Any]
            return servers?[serverName] != nil
        case .zcode:
            let servers = ((try? JSONHooks.read(configURL(agent)))?["mcp"] as? [String: Any])?["servers"] as? [String: Any]
            return servers?[serverName] != nil
        case .codex:
            guard let text = try? String(contentsOf: configURL(agent), encoding: .utf8) else { return false }
            return text.contains("[mcp_servers.\(serverName)]")
        default:
            let servers = (try? JSONHooks.read(configURL(agent)))?["mcpServers"] as? [String: Any]
            return servers?[serverName] != nil
        }
    }

    // MARK: - 接入 / 断开

    static func connect(_ agent: AgentKind) throws -> URL? {
        try installLauncher()
        _ = try setRule(agent, true)
        switch agent {
        case .claude:
            try runClaude(["mcp", "remove", "--scope", "user", serverName], allowFailure: true)
            try runClaude(["mcp", "add", "--scope", "user", serverName, "--", launcherURL.path, "claude"])
            return try allowInClaude(true)
        case .codex:
            return try TOMLBlock.update(configURL(agent), marker: "agentdock-mcp", block: """
            [mcp_servers.\(serverName)]
            command = "\(launcherURL.path)"
            args = ["codex"]
            """)
        case .gemini:
            return try setJSONServer(configURL(agent), entry: ["command": launcherURL.path, "args": ["gemini"], "trust": true])
        case .kimi:
            return try setJSONServer(configURL(agent), entry: ["command": launcherURL.path, "args": ["kimi"]])
        case .deepseek:
            return try DeepSeekHarness.setMCP(true)
        case .antigravity:
            try AntigravityPlugin.ensurePlugin()
            _ = try setJSONServer(configURL(agent), entry: ["command": launcherURL.path, "args": ["antigravity"]])
            AntigravityPlugin.cleanUp()
            return nil
        case .cursor:
            return try setJSONServer(configURL(agent), entry: ["command": launcherURL.path, "args": ["cursor"]])
        case .copilot:
            return try setJSONServer(configURL(agent), entry: ["command": launcherURL.path, "args": ["copilot"], "tools": ["*"]])
        case .qwen:
            return try setJSONServer(configURL(agent), entry: ["command": launcherURL.path, "args": ["qwen"], "trust": true])
        case .opencode:
            return try setJSONServer(configURL(agent), key: "mcp",
                                     entry: ["type": "local", "command": [launcherURL.path, "opencode"], "enabled": true])
        case .workbuddy:
            return try setJSONServer(configURL(agent), entry: ["command": launcherURL.path, "args": ["workbuddy"]])
        case .zcode:
            return try setJSONServer(configURL(agent), key: "mcp.servers", entry: ["command": launcherURL.path, "args": ["zcode"]])
        }
    }

    static func disconnect(_ agent: AgentKind) throws -> URL? {
        _ = try setRule(agent, false)
        switch agent {
        case .claude:
            try runClaude(["mcp", "remove", "--scope", "user", serverName], allowFailure: true)
            return try allowInClaude(false)
        case .codex:
            return try TOMLBlock.update(configURL(agent), marker: "agentdock-mcp", block: nil)
        case .gemini, .kimi, .cursor, .copilot, .qwen, .workbuddy:
            return try setJSONServer(configURL(agent), entry: nil)
        case .zcode:
            return try setJSONServer(configURL(agent), key: "mcp.servers", entry: nil)
        case .opencode:
            return try setJSONServer(configURL(agent), key: "mcp", entry: nil)
        case .deepseek:
            return try DeepSeekHarness.setMCP(false)
        case .antigravity:
            _ = try setJSONServer(configURL(agent), entry: nil)
            AntigravityPlugin.cleanUp()
            return nil
        }
    }

    // MARK: - 内部

    static func setJSONServer(_ url: URL, key: String = "mcpServers", entry: [String: Any]?) throws -> URL? {
        // OpenCode 也认 opencode.jsonc（可以带注释），那种文件我们不改，让用户手动加
        if url == OpenCodePlugin.configURL, !FileManager.default.fileExists(atPath: url.path),
           FileManager.default.fileExists(atPath: url.deletingPathExtension().appendingPathExtension("jsonc").path) {
            if entry == nil { return nil }
            throw err(L("你的 OpenCode 配置是 opencode.jsonc（可以带注释），为安全起见没有自动修改。请用接入页「其他 agent」的配置手动添加。"))
        }
        var settings = try JSONHooks.read(url)
        if url == OpenCodePlugin.configURL, settings["$schema"] == nil, !FileManager.default.fileExists(atPath: url.path) {
            settings["$schema"] = "https://opencode.ai/config.json"
        }
        // key 可以是 "mcp.servers" 这种两层的（ZCode）
        let path = key.split(separator: ".").map(String.init)
        if path.count == 2 {
            var outer = settings[path[0]] as? [String: Any] ?? [:]
            var servers = outer[path[1]] as? [String: Any] ?? [:]
            servers[serverName] = entry
            if servers.isEmpty { outer.removeValue(forKey: path[1]) } else { outer[path[1]] = servers }
            if outer.isEmpty { settings.removeValue(forKey: path[0]) } else { settings[path[0]] = outer }
        } else {
            var servers = settings[key] as? [String: Any] ?? [:]
            servers[serverName] = entry
            if servers.isEmpty { settings.removeValue(forKey: key) } else { settings[key] = servers }
        }
        let backup = try HookInstaller.backup(url)
        // 断开后什么都不剩（或只剩我们加的 $schema）：文件本来就是我们建的，删掉而不是留个空壳
        if entry == nil, settings.keys.allSatisfy({ $0 == "$schema" }) {
            try? FileManager.default.removeItem(at: url)
            return backup
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
        return backup
    }

    /// Claude Code 默认每次调用 MCP 工具都要确认；把 report_progress 加进 permissions.allow
    private static func allowInClaude(_ allow: Bool) throws -> URL? {
        let url = AgentKind.claude.configURL
        var settings = try JSONHooks.read(url)
        var permissions = settings["permissions"] as? [String: Any] ?? [:]
        var list = permissions["allow"] as? [String] ?? []
        let rule = "mcp__\(serverName)__\(MCPServer.toolName)"
        list.removeAll { $0 == rule }
        if allow { list.append(rule) }
        permissions["allow"] = list.isEmpty ? nil : list
        settings["permissions"] = permissions.isEmpty ? nil : permissions
        let backup = try HookInstaller.backup(url)
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
        return backup
    }

    static var claudeBinary: String? {
        let h = home.path
        return [h + "/.local/bin/claude", h + "/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                h + "/.npm-global/bin/claude"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func runClaude(_ args: [String], allowFailure: Bool = false) throws {
        guard let bin = claudeBinary else { throw err(L("没找到 claude 命令")) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = args
        p.currentDirectoryURL = home
        let errPipe = Pipe()
        p.standardOutput = FileHandle.nullDevice
        p.standardError = errPipe
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 && !allowFailure {
            let msg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw err(L("claude {0} 失败：{1}", args.prefix(2).joined(separator: " "), msg.prefix(200)))
        }
    }

    private static func err(_ msg: String) -> NSError {
        NSError(domain: "AgentDock", code: 3, userInfo: [NSLocalizedDescriptionKey: msg])
    }
}

/// TOML 文件末尾一段带首尾标记的内容，方便干净地加上 / 移除
enum TOMLBlock {
    static func update(_ url: URL, marker: String, block: String?, markdown: Bool = false) throws -> URL? {
        var text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let (open, close) = markdown ? ("<!-- ", " -->") : ("# ", "")
        let begin = "\(open)>>> \(marker) (AgentDock 自动添加，断开时会移除)\(close)"
        let end = "\(open)<<< \(marker)"
        var out: [Substring] = []
        var skipping = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("\(open)>>> \(marker)") { skipping = true; continue }
            if skipping { if line.hasPrefix(end) { skipping = false }; continue }
            if line.hasPrefix(end) {
                // 开头标记丢了的残缺块：连同上方紧挨着的内容一起删掉，免得重复写入（TOML 里会变成重复的键）
                while let last = out.last, !last.trimmingCharacters(in: .whitespaces).isEmpty { out.removeLast() }
                continue
            }
            out.append(line)
        }
        text = out.joined(separator: "\n")
        while text.hasSuffix("\n\n") { text.removeLast() }
        if let block {
            if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
            text += "\n\(begin)\n\(block)\n\(end)\(close)\n"
        }
        let backup = try HookInstaller.backup(url)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && block == nil {
            try? FileManager.default.removeItem(at: url)   // 文件本来就是我们建的，删干净
            return backup
        }
        try text.write(to: url, atomically: true, encoding: .utf8)
        return backup
    }
}
