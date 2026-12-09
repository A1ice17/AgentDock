import Foundation

/// Google Antigravity 的接入：放一个 AgentDock 自己的插件 `~/.gemini/config/plugins/agentdock/`，
/// 不改用户的任何已有文件。插件默认启用，断开时删掉自己的文件，空了就删整个文件夹。
///
/// 插件里可以有：
/// - `hooks.json`：会话状态。插件里的 hook 命令只能写插件内的 `./` 路径，所以放一个转发脚本 `./agentdock-hook`。
///   Antigravity 要求 hook 往 stdout 写 JSON，转发脚本最后输出 `{}`（不做任何决定，照常执行）。
/// - `mcp_config.json`：进度汇报工具（格式同 Antigravity 自己的 mcp_config.json）
/// - `rules/AGENTS.md`：提醒它汇报进度（MCPInstaller 写）
enum AntigravityPlugin {
    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// Antigravity 的全局配置目录（skills、mcp_config.json、plugins 都在这里）
    static var configRoot: URL { home.appendingPathComponent(".gemini/config") }
    static var dir: URL { configRoot.appendingPathComponent("plugins/agentdock") }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: "/Applications/Antigravity.app")
            || FileManager.default.fileExists(atPath: configRoot.path)
    }

    static var hookSummary: String {
        """
        不改你已有的任何配置，只在 Antigravity 的插件目录里放一个 AgentDock 插件：
        1. \(dir.path)/plugin.json
        2. hooks.json：会话开始、调用工具、结束时把事件转发给本机的 AgentDock（不联网）
        3. 转发脚本 agentdock-hook（Antigravity 只允许插件内的脚本），以及 \(HookInstaller.hookScriptURL.path)
        Antigravity 的 hook 不会等你批准，所以它要你确认的操作还是在 Antigravity 里点。
        断开时删掉这些文件。只对新开的对话生效。
        """
    }

    static func ensurePlugin() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "name": "agentdock",
            "displayName": "AgentDock",
            "description": "把会话状态和进度发给本机的 AgentDock 小组件（不联网）。由 AgentDock 自动安装，在 AgentDock 里断开即可移除。",
        ]
        let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: dir.appendingPathComponent("plugin.json"), options: .atomic)
    }

    static func connectHooks(events: [String]) throws {
        try HookInstaller.installScript()
        try ensurePlugin()

        let script = """
        #!/bin/bash
        # AgentDock：把 Antigravity 的 hook 事件转发给本机的 AgentDock，然后照常放行。
        "$HOME/.agentdock/agentdock-hook.sh" antigravity
        echo '{}'

        """
        let scriptURL = dir.appendingPathComponent("agentdock-hook")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        // 工具事件要包一层 matcher；其他事件直接是处理器列表
        let handler: [String: Any] = ["type": "command", "command": "./agentdock-hook", "timeout": 5]
        var spec: [String: Any] = [:]
        for event in events {
            spec[event] = ["PreToolUse", "PostToolUse"].contains(event) ? [["matcher": "*", "hooks": [handler]]] : [handler]
        }
        let data = try JSONSerialization.data(withJSONObject: ["agentdock": spec], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: dir.appendingPathComponent("hooks.json"), options: .atomic)
    }

    static func disconnectHooks() throws {
        let fm = FileManager.default
        try? fm.removeItem(at: dir.appendingPathComponent("hooks.json"))
        try? fm.removeItem(at: dir.appendingPathComponent("agentdock-hook"))
        cleanUp()
    }

    /// 插件里只剩 plugin.json（和空的 mcp_config.json / rules）时，整个删掉
    static func cleanUp() {
        let fm = FileManager.default
        // 插件里的文件都是 AgentDock 自己生成的，改的时候留下的备份没有用
        for sub in [dir, dir.appendingPathComponent("rules")] {
            for name in (try? fm.contentsOfDirectory(atPath: sub.path)) ?? [] where name.contains(".agentdock-backup-") {
                try? fm.removeItem(at: sub.appendingPathComponent(name))
            }
        }
        let mcp = dir.appendingPathComponent("mcp_config.json")
        if let obj = try? JSONSerialization.jsonObject(with: Data(contentsOf: mcp)) as? [String: Any], obj.isEmpty {
            try? fm.removeItem(at: mcp)
        }
        let rules = dir.appendingPathComponent("rules")
        if (try? fm.contentsOfDirectory(atPath: rules.path))?.isEmpty == true { try? fm.removeItem(at: rules) }
        let rest = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0 != "plugin.json" && $0 != ".DS_Store" }
        if rest.isEmpty { try? fm.removeItem(at: dir) }
    }
}
