import AppKit

// 在 app 里接入 / 断开各家 agent。
// 原则：只增删命令里带 agentdock-hook 的条目，用户自己的配置不受影响；改任何文件前先备份。

enum AgentKind: String, CaseIterable, Identifiable {
    case claude, codex, gemini, kimi, deepseek, antigravity, cursor, copilot, qwen, opencode, workbuddy, zcode

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        case .kimi: "Kimi Code"
        case .deepseek: "DeepSeek"
        case .antigravity: "Antigravity"
        case .cursor: "Cursor"
        case .copilot: "Copilot CLI"
        case .qwen: "Qwen Code"
        case .opencode: "OpenCode"
        case .workbuddy: "WorkBuddy"
        case .zcode: "ZCode"
        }
    }

    static func from(header: String?) -> AgentKind {
        header.flatMap { AgentKind(rawValue: $0.lowercased()) } ?? .claude
    }

    static var connected: [AgentKind] { allCases.filter(\.isConnected) }
    static var anyConnected: Bool { allCases.contains(where: \.isConnected) }

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// 要改的配置文件
    var configURL: URL {
        let env = ProcessInfo.processInfo.environment
        switch self {
        case .claude:
            let dir = env["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) } ?? Self.home.appendingPathComponent(".claude")
            return dir.appendingPathComponent("settings.json")
        case .codex:
            return codexHome.appendingPathComponent("hooks.json")
        case .gemini:
            return Self.home.appendingPathComponent(".gemini/settings.json")
        case .kimi:
            let dir = env["KIMI_CODE_HOME"].map { URL(fileURLWithPath: $0) } ?? Self.home.appendingPathComponent(".kimi-code")
            return dir.appendingPathComponent("config.toml")
        case .deepseek:
            return DeepSeekHarness.patchURL
        case .antigravity:
            return AntigravityPlugin.dir.appendingPathComponent("hooks.json")
        case .cursor:
            return CursorHooks.url
        case .copilot:
            return CopilotHooks.url
        case .qwen:
            return Self.home.appendingPathComponent(".qwen/settings.json")
        case .opencode:
            return OpenCodePlugin.url
        case .workbuddy:
            return Self.workbuddyHome.appendingPathComponent("settings.json")
        case .zcode:
            return ZCodeHooks.url
        }
    }

    /// WorkBuddy（腾讯，内置 CodeBuddy Code 引擎）的配置目录
    static var workbuddyHome: URL {
        ProcessInfo.processInfo.environment["WORKBUDDY_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".workbuddy")
    }

    var codexHome: URL {
        ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? Self.home.appendingPathComponent(".codex")
    }

    /// 本机有没有装这个 agent（找配置目录或可执行文件）
    var isInstalled: Bool {
        let fm = FileManager.default
        switch self {
        case .claude: return fm.fileExists(atPath: configURL.deletingLastPathComponent().path)
        case .codex: return fm.fileExists(atPath: codexHome.path) || CodexTrust.binary != nil
        case .gemini: return fm.fileExists(atPath: Self.home.appendingPathComponent(".gemini").path) || Self.which("gemini")
        case .kimi: return fm.fileExists(atPath: configURL.deletingLastPathComponent().path) || Self.which("kimi")
        case .deepseek: return DeepSeekHarness.isInstalled
        case .antigravity: return AntigravityPlugin.isInstalled
        case .cursor: return CursorHooks.isInstalled
        case .copilot: return fm.fileExists(atPath: CopilotHooks.home.path) || Self.which("copilot")
        case .qwen: return fm.fileExists(atPath: configURL.deletingLastPathComponent().path) || Self.which("qwen")
        case .opencode: return OpenCodePlugin.isInstalled
        case .workbuddy:
            return fm.fileExists(atPath: Self.workbuddyHome.path)
                || NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.tencent.workbuddy.mac") != nil
        case .zcode: return ZCodeHooks.isInstalled
        }
    }

    /// 这家 agent 的 hook 事件名
    var events: [String] {
        switch self {
        case .claude: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Notification", "Stop", "SessionEnd"]
        case .codex: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Stop", "SessionEnd"]
        case .gemini: ["SessionStart", "BeforeAgent", "BeforeTool", "AfterTool", "Notification", "AfterAgent", "SessionEnd"]
        case .kimi: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "PermissionResult", "Notification", "Stop", "SessionEnd"]
        // DeepSeek Harness 借用 Claude Code 格式的 hook 插件，它只支持这 5 个
        case .deepseek: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop"]
        // Antigravity 没有「用户提交」事件，用 PreInvocation（每次调用模型前）里的 lastUserInput 判断新一轮。
        // 不接 PreToolUse：它要求 hook 回答「允许 / 拒绝」，回空对象会被新版 Antigravity 当成拒绝，拦下所有工具调用
        case .antigravity: ["SessionStart", "PreInvocation", "PostToolUse", "Stop"]
        // Cursor 的 preToolUse 要求输出「允许 / 拒绝」，我们不碰它的权限，只用事后的 postToolUse
        case .cursor: ["sessionStart", "beforeSubmitPrompt", "postToolUse", "postToolUseFailure", "stop", "sessionEnd"]
        // Copilot CLI 用大驼峰事件名时，数据字段和 Claude Code 一样
        case .copilot: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop", "SessionEnd"]
        case .qwen: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Notification", "Stop", "StopFailure", "SessionEnd"]
        // OpenCode 用插件，事件在插件里转换好再发
        case .opencode: ["session.created", "chat.message", "tool.execute.before", "tool.execute.after", "session.idle", "permission.updated"]
        // WorkBuddy 的 hook 和 Claude Code 同格式
        case .workbuddy: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Notification", "Stop", "SessionEnd"]
        // ZCode 支持的事件比较少，没有 SessionEnd / Notification
        case .zcode: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest", "Stop"]
        }
    }

    var command: String { HookInstaller.hookScriptURL.path + " " + rawValue }

    /// 接入确认框里给用户看的改动说明
    var changeSummary: String {
        if self == .deepseek { return DeepSeekHarness.hookSummary }
        if self == .antigravity { return AntigravityPlugin.hookSummary }
        if self == .cursor { return CursorHooks.summary }
        if self == .copilot { return CopilotHooks.summary }
        if self == .opencode { return OpenCodePlugin.summary }
        if self == .zcode { return ZCodeHooks.summary(events: events) }
        var lines = [
            L("1. 先备份 {0}", configURL.path),
            L("2. 在里面添加 {0} 个 hook，把会话事件转发给本机的 AgentDock（不联网）", events.count),
            L("3. 写入转发脚本 {0}", HookInstaller.hookScriptURL.path),
        ]
        if self == .codex {
            lines.append(L("4. 在 {0} 里把这几个 hook 标记为「已信任」（等同于你在 Codex 里用 /hooks 逐个批准）", codexHome.appendingPathComponent("config.toml").path))
        }
        lines.append(L("你已有的其他设置和 hook 不会改动。只对新开的 {0} 会话生效。", displayName))
        return lines.joined(separator: "\n")
    }

    /// 旧版本接入的配置（PermissionRequest 只等 5 秒、或命令没带 agent 名）需要升级
    var needsUpgrade: Bool {
        // 0.2.1 及以前的 Antigravity 插件接了 PreToolUse，会拦下 Antigravity 的所有工具调用
        if self == .antigravity {
            guard isConnected, let spec = (try? JSONHooks.read(configURL))?["agentdock"] as? [String: Any] else { return false }
            return spec["PreToolUse"] != nil
        }
        guard self == .claude || self == .codex, isConnected,
              let hooks = (try? JSONHooks.read(configURL))?["hooks"] as? [String: Any] else { return false }
        let ours = ((hooks["PermissionRequest"] as? [[String: Any]]) ?? []).flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }
            .filter { ($0["command"] as? String)?.contains(HookInstaller.mark) == true }
        return ours.contains { ($0["timeout"] as? Int) != 45 || ($0["command"] as? String) != command }
    }

    var isConnected: Bool {
        switch self {
        case .deepseek:
            return DeepSeekHarness.hooksConnected
        case .antigravity, .copilot, .opencode:
            return FileManager.default.fileExists(atPath: configURL.path)
        case .cursor:
            return CursorHooks.isConnected
        case .zcode:
            return ZCodeHooks.isConnected(events: events)
        case .kimi:
            guard let text = try? String(contentsOf: configURL, encoding: .utf8) else { return false }
            return text.contains(HookInstaller.mark)
        default:
            guard let hooks = (try? JSONHooks.read(configURL))?["hooks"] as? [String: Any] else { return false }
            return events.allSatisfy { JSONHooks.contains(hooks[$0]) }
        }
    }

    /// 接入；返回备份文件位置和需要用户留意的提示
    func connect() throws -> (backup: URL?, note: String?) {
        try HookInstaller.installScript()
        switch self {
        case .claude:
            return (try JSONHooks.update(configURL, events: events, install: true) { event in
                var g: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": event == "PermissionRequest" ? 45 : 5]]]
                if ["PreToolUse", "PostToolUse", "PermissionRequest"].contains(event) { g["matcher"] = "*" }
                return g
            }, nil)
        case .codex:
            let backup = try JSONHooks.update(configURL, events: events, install: true) { event in
                var g: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": event == "SessionEnd" ? 3 : (event == "PermissionRequest" ? 45 : 5)]]]
                if ["PreToolUse", "PostToolUse", "PermissionRequest"].contains(event) { g["matcher"] = "*" }
                return g
            }
            do {
                try CodexTrust.trustOurHooks(codexHome: codexHome)
                let appRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").isEmpty
                return (backup, appRunning ? L("Codex app 正在运行，它只在启动时读取 hook。请完全退出（⌘Q）再重新打开，然后新开一个对话。") : nil)
            } catch {
                return (backup, L("hook 已写入，但没能自动标记为信任（{0}）。请在 Codex 里输入 /hooks，把 AgentDock 的几个 hook 设为信任。", error.localizedDescription))
            }
        case .gemini:
            return (try JSONHooks.update(configURL, events: events, install: true) { _ in
                ["hooks": [["type": "command", "command": command, "timeout": 5000]]]   // Gemini 的超时单位是毫秒
            }, nil)
        case .kimi:
            return (try KimiHooks.update(configURL, events: events, command: command, install: true), nil)
        case .deepseek:
            return (try DeepSeekHarness.connectHooks(events: events, command: command), nil)
        case .antigravity:
            try AntigravityPlugin.connectHooks(events: events)
            return (nil, L("只对新开的 Antigravity 对话生效。"))
        case .cursor:
            return (try CursorHooks.connect(events: events, command: command), L("Cursor 正在运行的话，重启一次 Cursor 再新开对话。"))
        case .copilot:
            try CopilotHooks.connect(events: events, command: command)
            return (nil, nil)
        case .qwen:
            return (try JSONHooks.update(configURL, events: events, install: true) { event in
                // Qwen 的 timeout 单位是秒；权限请求挂着等你在 AgentDock 里批准，给足时间
                var g: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": event == "PermissionRequest" ? 45 : 5]]]
                if ["PreToolUse", "PostToolUse", "PermissionRequest"].contains(event) { g["matcher"] = "*" }
                return g
            }, nil)
        case .opencode:
            try OpenCodePlugin.install()
            return (nil, L("只对新启动的 OpenCode 生效。"))
        case .workbuddy:
            let backup = try JSONHooks.update(configURL, events: events, install: true) { event in
                var g: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": event == "PermissionRequest" ? 45 : 5]]]
                if ["PreToolUse", "PostToolUse", "PermissionRequest"].contains(event) { g["matcher"] = "*" }
                return g
            }
            let running = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.tencent.workbuddy.mac").isEmpty
            return (backup, running ? L("WorkBuddy 正在运行，请退出（⌘Q）再重新打开，然后新开一个对话。") : nil)
        case .zcode:
            return (try ZCodeHooks.update(events: events, command: command, install: true), L("只对新开的 ZCode 会话生效。"))
        }
    }

    func disconnect() throws -> URL? {
        switch self {
        case .deepseek:
            return try DeepSeekHarness.disconnectHooks()
        case .antigravity:
            try AntigravityPlugin.disconnectHooks()
            return nil
        case .cursor:
            return try CursorHooks.disconnect()
        case .copilot:
            try? FileManager.default.removeItem(at: configURL)
            return nil
        case .opencode:
            try? FileManager.default.removeItem(at: configURL)
            return nil
        case .kimi:
            return try KimiHooks.update(configURL, events: events, command: command, install: false)
        case .zcode:
            return try ZCodeHooks.update(events: events, command: command, install: false)
        case .codex:
            try? CodexTrust.untrustOurHooks(codexHome: codexHome)
            return try JSONHooks.update(configURL, events: events, install: false) { _ in [:] }
        default:
            return try JSONHooks.update(configURL, events: events, install: false) { _ in [:] }
        }
    }

    private static func which(_ name: String) -> Bool {
        ["/opt/homebrew/bin", "/usr/local/bin", home.appendingPathComponent(".local/bin").path, home.appendingPathComponent(".npm-global/bin").path]
            .contains { FileManager.default.isExecutableFile(atPath: $0 + "/" + name) }
    }
}

enum HookInstaller {
    static let mark = "agentdock-hook"

    static var hookScriptURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agentdock/agentdock-hook.sh")
    }

    // 兼容旧调用
    static var isConnected: Bool { AgentKind.anyConnected }

    /// 和 hooks/agentdock-hook.sh 内容一致
    static let hookScript = """
    #!/bin/bash
    # AgentDock hook：把各家 agent 的 hook 事件转发给本机的 AgentDock。
    # 用法：agentdock-hook.sh <agent>   agent = claude | codex | gemini | kimi | qwen | workbuddy | zcode | cursor | copilot …
    # 设计原则：永远不阻塞、不影响 agent 的正常流程；除了 Cursor 要求的空回复，不输出任何东西。
    # AgentDock 没在运行时，curl 会在 1 秒内静默失败。

    agent="${1:-claude}"
    payload="$(cat)"
    term="${__CFBundleIdentifier:-$TERM_PROGRAM}"

    # 权限请求（Claude Code / Codex / Qwen Code / WorkBuddy / ZCode）：挂着等你在 AgentDock 里点「批准 / 拒绝」，最多 30 秒。
    # 没点、点了「去终端处理」、或 AgentDock 没开，都不输出任何东西，照常在终端里问你。
    case "$agent" in claude|codex|qwen|workbuddy|zcode)
      if printf '%s' "$payload" | grep -q '"hook_event_name" *: *"PermissionRequest"'; then
        printf '%s' "$payload" | curl -s -m 35 \\
          -X POST -H 'Content-Type: application/json' \\
          -H "X-AgentDock-Term: ${term}" \\
          -H "X-AgentDock-Agent: ${agent}" \\
          --data-binary @- \\
          http://127.0.0.1:47321/decide 2>/dev/null &
        pid=$!
        # 你在 agent 自己的界面里先批准 / 拒绝了，agent 会停掉这个 hook：连 curl 一起停，AgentDock 才知道该收起弹窗
        trap 'kill "$pid" 2>/dev/null; exit 0' TERM INT HUP
        wait "$pid"
        exit 0
      fi
    esac

    printf '%s' "$payload" | curl -s -m 1 -o /dev/null \\
      -X POST -H 'Content-Type: application/json' \\
      -H "X-AgentDock-Term: ${term}" \\
      -H "X-AgentDock-Agent: ${agent}" \\
      --data-binary @- \\
      http://127.0.0.1:47321/event >/dev/null 2>&1 &

    # Cursor 要求 hook 在标准输出回一个 JSON；回空对象表示「照常继续」
    if [ "$agent" = cursor ]; then
      if printf '%s' "$payload" | grep -q '"hook_event_name" *: *"beforeSubmitPrompt"'; then
        echo '{"continue":true}'
      else
        echo '{}'
      fi
    fi

    exit 0

    """

    static func installScript() throws {
        try FileManager.default.createDirectory(at: hookScriptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try hookScript.write(to: hookScriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hookScriptURL.path)
    }

    /// 启动时：脚本已存在但是旧版本，就更新成新版（只动我们自己的文件）
    static func refreshScriptIfInstalled() {
        guard let current = try? String(contentsOf: hookScriptURL, encoding: .utf8), current != hookScript else { return }
        try? installScript()
    }

    static func backup(_ url: URL) throws -> URL? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let base = url.lastPathComponent + ".agentdock-backup-\(Int(Date().timeIntervalSince1970))"
        var dest = url.deletingLastPathComponent().appendingPathComponent(base)
        var n = 2
        // 同一秒里备份了不止一次（比如先清理旧配置再写新的）：加序号，不覆盖前一份
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = url.deletingLastPathComponent().appendingPathComponent("\(base)-\(n)")
            n += 1
        }
        try FileManager.default.copyItem(at: url, to: dest)
        return dest
    }
}

// MARK: - JSON 格式（Claude Code / Codex / Gemini）：{"hooks": {事件: [{matcher?, hooks: [{type, command}]}]}}

enum JSONHooks {
    static func read(_ url: URL) throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let data = try Data(contentsOf: url)
        if data.isEmpty { return [:] }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "AgentDock", code: 1, userInfo: [NSLocalizedDescriptionKey: L("{0} 不是有效的 JSON，为安全起见没有修改", url.lastPathComponent)])
        }
        return obj
    }

    static func contains(_ value: Any?) -> Bool {
        ((value as? [[String: Any]]) ?? []).contains { group in
            ((group["hooks"] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String)?.contains(HookInstaller.mark) == true }
        }
    }

    static func update(_ url: URL, events: [String], install: Bool, group: (String) -> [String: Any]) throws -> URL? {
        var settings = try read(url)
        var hooks = stripOurs(settings["hooks"] as? [String: Any] ?? [:])
        if install {
            for event in events {
                hooks[event] = ((hooks[event] as? [[String: Any]]) ?? []) + [group(event)]
            }
        }
        if hooks.isEmpty { settings.removeValue(forKey: "hooks") } else { settings["hooks"] = hooks }

        let backup = try HookInstaller.backup(url)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
        return backup
    }

    static func stripOurs(_ hooks: [String: Any]) -> [String: Any] {
        var cleaned: [String: Any] = [:]
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { cleaned[event] = value; continue }
            let kept: [[String: Any]] = groups.compactMap { group in
                let inner = ((group["hooks"] as? [[String: Any]]) ?? []).filter { ($0["command"] as? String)?.contains(HookInstaller.mark) != true }
                guard !inner.isEmpty else { return nil }
                var g = group; g["hooks"] = inner; return g
            }
            if !kept.isEmpty { cleaned[event] = kept }
        }
        return cleaned
    }
}

// MARK: - ZCode（智谱）：~/.zcode/cli/config.json
// 格式和 Claude Code 接近，但多一层：{"hooks": {"enabled": true, "events": {事件: [{matcher?, hooks: [{type, command, timeoutMs}]}]}}
// MCP 在同一个文件的 mcp.servers 里（见 MCPInstaller）

enum ZCodeHooks {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".zcode") }
    static var url: URL { home.appendingPathComponent("cli/config.json") }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: home.path)
            || ["/Applications/ZCode.app", FileManager.default.homeDirectoryForCurrentUser.path + "/Applications/ZCode.app"]
                .contains { FileManager.default.fileExists(atPath: $0) }
    }

    static func isConnected(events: [String]) -> Bool {
        guard let hooks = (try? JSONHooks.read(url))?["hooks"] as? [String: Any],
              let byEvent = hooks["events"] as? [String: Any] else { return false }
        return events.allSatisfy { JSONHooks.contains(byEvent[$0]) }
    }

    static func summary(events: [String]) -> String {
        [
            L("1. 先备份 {0}（没有就新建）", url.path),
            L("2. 在 hooks.events 里添加 {0} 个 hook，把会话事件转发给本机的 AgentDock（不联网）", events.count),
            L("3. 写入转发脚本 {0}", HookInstaller.hookScriptURL.path),
            L("你已有的其他设置和 hook 不会改动。只对新开的 {0} 会话生效。", "ZCode"),
        ].joined(separator: "\n")
    }

    static func update(events: [String], command: String, install: Bool) throws -> URL? {
        var settings = try JSONHooks.read(url)
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        var byEvent = JSONHooks.stripOurs(hooks["events"] as? [String: Any] ?? [:])
        if install {
            for event in events {
                var g: [String: Any] = ["hooks": [["type": "command", "command": command, "timeoutMs": event == "PermissionRequest" ? 45000 : 5000]]]
                if ["PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest"].contains(event) { g["matcher"] = "*" }
                byEvent[event] = ((byEvent[event] as? [[String: Any]]) ?? []) + [g]
            }
        }
        if byEvent.isEmpty { hooks.removeValue(forKey: "events") } else { hooks["events"] = byEvent }
        if hooks.isEmpty { settings.removeValue(forKey: "hooks") } else { settings["hooks"] = hooks }

        let backup = try HookInstaller.backup(url)
        if !install, settings.isEmpty, backup != nil {   // 文件只剩我们加的东西：删掉，备份留着
            try? FileManager.default.removeItem(at: url)
            return backup
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
        return backup
    }
}

// MARK: - TOML 格式（Kimi Code）：在 config.toml 末尾追加 [[hooks]]，用注释标记首尾，方便干净地移除

enum KimiHooks {
    static let begin = "# >>> agentdock-hook (AgentDock 自动添加，断开时会移除)"
    static let end = "# <<< agentdock-hook"

    static func update(_ url: URL, events: [String], command: String, install: Bool) throws -> URL? {
        var text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        text = strip(text)
        if install {
            var block = "\n\(begin)\n"
            for e in events {
                block += "[[hooks]]\nevent = \"\(e)\"\ncommand = \"\(command)\"\ntimeout = 5\n\n"
            }
            block += "\(end)\n"
            if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
            text += block
        }
        let backup = try HookInstaller.backup(url)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return backup
    }

    private static func strip(_ text: String) -> String {
        var out: [Substring] = []
        var skipping = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("# >>> agentdock-hook") { skipping = true; continue }
            if skipping { if line.hasPrefix(end) { skipping = false }; continue }
            out.append(line)
        }
        var result = out.joined(separator: "\n")
        while result.hasSuffix("\n\n") { result.removeLast() }
        return result
    }
}

// MARK: - Codex 的 hook 信任
// Codex 只运行被信任的 hook：信任记录写在 config.toml 的 [hooks.state."<key>"] trusted_hash。
// key 和 hash 通过 Codex 自带的 app-server（hooks/list）获取，和你在 Codex 里用 /hooks 批准是一样的效果。

enum CodexTrust {
    static var binary: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            "/opt/homebrew/bin/codex", "/usr/local/bin/codex",
            home + "/.local/bin/codex", home + "/.npm-global/bin/codex",
        ].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static var stateURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agentdock/codex-trusted-keys.json")
    }

    static func trustOurHooks(codexHome: URL) throws {
        guard let binary else { throw err(L("没找到 codex 可执行文件")) }
        let hooks = try listHooks(binary: binary, codexHome: codexHome)
            .filter { ($0["command"] as? String)?.contains(HookInstaller.mark) == true }
        guard !hooks.isEmpty else { throw err(L("Codex 没有读到 AgentDock 的 hook")) }

        let configURL = codexHome.appendingPathComponent("config.toml")
        var text = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        let keys = hooks.compactMap { $0["key"] as? String }
        text = removeTables(text, keys: keys + previousKeys())
        _ = try HookInstaller.backup(configURL)
        if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
        for h in hooks {
            guard let key = h["key"] as? String, let hash = h["currentHash"] as? String else { continue }
            text += "\n[hooks.state.\"\(escape(key))\"]\ntrusted_hash = \"\(hash)\"\n"
        }
        try text.write(to: configURL, atomically: true, encoding: .utf8)
        try JSONSerialization.data(withJSONObject: keys).write(to: stateURL)
    }

    static func untrustOurHooks(codexHome: URL) throws {
        let keys = previousKeys()
        guard !keys.isEmpty else { return }
        let configURL = codexHome.appendingPathComponent("config.toml")
        guard let text = try? String(contentsOf: configURL, encoding: .utf8) else { return }
        _ = try HookInstaller.backup(configURL)
        try removeTables(text, keys: keys).write(to: configURL, atomically: true, encoding: .utf8)
        try? FileManager.default.removeItem(at: stateURL)
    }

    private static func previousKeys() -> [String] {
        guard let data = try? Data(contentsOf: stateURL) else { return [] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String]) ?? []
    }

    /// 删掉 [hooks.state."key"] 这几张表（表头到下一个表头之间）
    private static func removeTables(_ text: String, keys: [String]) -> String {
        let headers = Set(keys.map { "[hooks.state.\"\(escape($0))\"]" })
        var out: [Substring] = []
        var skipping = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("[") { skipping = headers.contains(t) }
            // 注释不属于我们写的信任表（比如紧跟着的 # >>> agentdock-mcp 标记），删到这里为止
            else if t.hasPrefix("#") { skipping = false }
            if !skipping { out.append(line) }
        }
        var result = out.joined(separator: "\n")
        while result.hasSuffix("\n\n\n") { result.removeLast() }
        return result
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// 启动 codex app-server，走 JSON-RPC 拿到 hooks/list
    private static func listHooks(binary: String, codexHome: URL) throws -> [[String: Any]] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: binary)
        p.arguments = ["app-server"]
        var env = ProcessInfo.processInfo.environment
        env["CODEX_HOME"] = codexHome.path
        p.environment = env
        let home = FileManager.default.homeDirectoryForCurrentUser
        p.currentDirectoryURL = home
        let input = Pipe(), output = Pipe()
        p.standardInput = input
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        try p.run()
        defer { p.terminate() }
        // 看门狗：15 秒没结果就结束进程，下面的读取会收到 EOF 退出
        DispatchQueue.global().asyncAfter(deadline: .now() + 15) { if p.isRunning { p.terminate() } }

        func send(_ obj: [String: Any]) throws {
            var data = try JSONSerialization.data(withJSONObject: obj)
            data.append(0x0A)
            input.fileHandleForWriting.write(data)
        }
        try send(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["clientInfo": ["name": "agentdock", "version": "0.1"]]])
        try send(["jsonrpc": "2.0", "method": "initialized", "params": [:] as [String: Any]])
        try send(["jsonrpc": "2.0", "id": 2, "method": "hooks/list", "params": ["cwds": [home.path]]])

        // 逐行读，最多等 15 秒
        let deadline = Date().addingTimeInterval(15)
        var buffer = Data()
        let reader = output.fileHandleForReading
        while Date() < deadline {
            let chunk = reader.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            while let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<nl]
                buffer.removeSubrange(buffer.startIndex...nl)
                guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      (obj["id"] as? Int) == 2 else { continue }
                let data = ((obj["result"] as? [String: Any])?["data"] as? [[String: Any]]) ?? []
                return data.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }
            }
        }
        throw err(L("Codex 没有响应"))
    }

    private static func err(_ msg: String) -> NSError {
        NSError(domain: "AgentDock", code: 2, userInfo: [NSLocalizedDescriptionKey: msg])
    }
}
