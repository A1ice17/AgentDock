import Foundation

/// DeepSeek Harness（DSH）的接入。
/// DSH 本身没有 hook，但它的配置 `~/.dsh/profiles/desktop/cordis.patch.yml`（YAML 列表）可以插入插件：
/// - hook：`@deepseek-ai/dsh-hooks-claude-code` 插件读一份 Claude Code 格式的 hook 配置。
///   不能直接指向 ~/.claude/settings.json，那里的命令带的是 `claude`，DSH 的会话会被认成 Claude。
///   所以单独生成 `~/.agentdock/dsh-hooks.json`，命令带 `deepseek`。
/// - 进度汇报：`@deepseek-ai/dsh-mcp-client` 插件，一个条目对应一个 MCP 工具（stdio）。
/// 两段都放在带首尾标记的块里，断开时整块删除；改文件前先备份。DSH 会自动重新读取这个文件。
enum DeepSeekHarness {
    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    static var dshHome: URL {
        ProcessInfo.processInfo.environment["DSH_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".dsh")
    }

    static var patchURL: URL { dshHome.appendingPathComponent("profiles/desktop/cordis.patch.yml") }
    static var hooksFileURL: URL { home.appendingPathComponent(".agentdock/dsh-hooks.json") }

    static var isInstalled: Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: patchURL.deletingLastPathComponent().path)
            || fm.fileExists(atPath: "/Applications/DeepSeek Harness.app")
    }

    private static let hookMarker = "agentdock-hook"
    private static let mcpMarker = "agentdock-mcp"

    private static var patchText: String { (try? String(contentsOf: patchURL, encoding: .utf8)) ?? "" }

    static var hooksConnected: Bool {
        patchText.contains("# >>> \(hookMarker)") && FileManager.default.fileExists(atPath: hooksFileURL.path)
    }

    static var mcpConnected: Bool { patchText.contains("# >>> \(mcpMarker)") }

    static var hookSummary: String {
        """
        1. 先备份 \(patchURL.path)
        2. 在末尾插入一个 @deepseek-ai/dsh-hooks-claude-code 条目，指向 \(hooksFileURL.path)
        3. 生成 \(hooksFileURL.path)（Claude Code 格式的 hook，把会话事件转发给本机的 AgentDock，不联网）
        4. 写入转发脚本 \(HookInstaller.hookScriptURL.path)
        DeepSeek Harness 只支持开始、提问、工具调用和结束这几个事件；不支持权限请求，所以批准还是要在 DeepSeek 里点。
        你已有的其他设置不会改动。
        """
    }

    // MARK: - hook

    static func connectHooks(events: [String], command: String) throws -> URL? {
        var hooks: [String: Any] = [:]
        for event in events {
            var group: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": 5]]]
            if ["PreToolUse", "PostToolUse"].contains(event) { group["matcher"] = "*" }
            hooks[event] = [group]
        }
        try FileManager.default.createDirectory(at: hooksFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: ["hooks": hooks], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: hooksFileURL, options: .atomic)

        try removeLegacyBlock()
        return try TOMLBlock.update(patchURL, marker: hookMarker, block: """
        - insert:
            - id: agentdock-hooks
              name: "@deepseek-ai/dsh-hooks-claude-code"
              config:
                configPath: \(yamlString(hooksFileURL.path))
        """)
    }

    static func disconnectHooks() throws -> URL? {
        try removeLegacyBlock()
        let backup = try TOMLBlock.update(patchURL, marker: hookMarker, block: nil)
        try? FileManager.default.removeItem(at: hooksFileURL)
        return backup
    }

    // MARK: - 进度汇报（MCP）

    static func setMCP(_ on: Bool) throws -> URL? {
        try TOMLBlock.update(patchURL, marker: mcpMarker, block: on ? """
        - insert:
            - id: agentdock-mcp
              name: "@deepseek-ai/dsh-mcp-client"
              config:
                serverName: \(MCPInstaller.serverName)
                transport: stdio
                command: \(yamlString(MCPInstaller.launcherURL.path))
                args: ['deepseek']
        """ : nil)
    }

    // MARK: - 内部

    /// 早期版本是手工加的一段（「# AgentDock hook 桥接」注释 + 指向 dsh-hooks.json 的 insert），接入 / 断开时顺手清掉，避免重复
    private static func removeLegacyBlock() throws {
        let lines = patchText.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.hasPrefix("# AgentDock hook 桥接") }),
              let end = lines[start...].firstIndex(where: { $0.contains("configPath:") && $0.contains("dsh-hooks.json") })
        else { return }
        var kept = lines
        kept.removeSubrange(start...end)
        _ = try HookInstaller.backup(patchURL)
        try kept.joined(separator: "\n").write(to: patchURL, atomically: true, encoding: .utf8)
    }

    /// 路径里可能有空格或中文，用单引号包起来（YAML 单引号里只需把 ' 写成 ''）
    private static func yamlString(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "''") + "'"
    }
}
