import AppKit
import Foundation

// 自定义 agent：你自己的 agent / harness，用一行命令登记进 AgentDock。
//
//   open "agentdock://connect?name=MyAgent&hooks=~/.myagent/settings.json&mcp=~/.myagent/mcp.json"
//
// 参数（除 name 外都可选，hooks / mcp 至少给一个）：
//   name   显示名
//   id     英文短名，用在事件来源和会话 id 里；不填就从 name 生成
//   hooks  Claude Code 格式的 hook 配置文件（JSON：{"hooks": {事件: [{matcher, hooks: [{type, command}]}]}}）
//   mcp    MCP 配置文件：.json 写进 mcpServers，.toml 写一段 [mcp_servers.agentdock]
//   rules  全局规则文件（Markdown），在末尾加一段提醒模型汇报进度
//   app    logo 用哪个 app 的图标：bundle id（com.example.app）或 .app 路径
//
// 打开链接后 AgentDock 会弹确认框，列出要改的文件；确认后先备份再写入。登记信息存在 ~/.agentdock/custom-agents.json。

struct CustomAgent: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var hooks: String?
    var mcp: String?
    var rules: String?
    var app: String?

    var hooksURL: URL? { hooks.map { URL(fileURLWithPath: $0) } }
    var mcpURL: URL? { mcp.map { URL(fileURLWithPath: $0) } }
    var rulesURL: URL? { rules.map { URL(fileURLWithPath: $0) } }

    static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop", "SessionEnd"]

    var hookCommand: String { HookInstaller.hookScriptURL.path + " " + id }

    /// 一行命令（给别人用、或者写进自己 harness 的安装脚本）
    var oneLiner: String {
        var items = [URLQueryItem(name: "name", value: name)]
        if id != CustomAgents.slug(name) { items.append(URLQueryItem(name: "id", value: id)) }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        func tilde(_ p: String) -> String { p.hasPrefix(home + "/") ? "~" + p.dropFirst(home.count) : p }
        if let hooks { items.append(URLQueryItem(name: "hooks", value: tilde(hooks))) }
        if let mcp { items.append(URLQueryItem(name: "mcp", value: tilde(mcp))) }
        if let rules { items.append(URLQueryItem(name: "rules", value: tilde(rules))) }
        if let app { items.append(URLQueryItem(name: "app", value: app)) }
        var c = URLComponents()
        c.scheme = "agentdock"; c.host = "connect"; c.queryItems = items
        return "open \"\(c.string ?? "")\""
    }

    var summary: String {
        var lines: [String] = []
        if let hooks {
            lines.append(L("· 先备份 {0}，在里面添加 {1} 个 hook（Claude Code 格式），把会话事件转发给本机的 AgentDock", hooks, Self.events.count))
        }
        if let mcp {
            let how = mcp.hasSuffix(".toml") ? L("在末尾加一段 [mcp_servers.agentdock]") : L("在 mcpServers 里加入 agentdock")
            lines.append(L("· 先备份 {0}，{1}（进度汇报工具）", mcp, how))
        }
        if let rules { lines.append(L("· 先备份 {0}，在末尾加一段提醒它汇报进度", rules)) }
        lines.append(L("· 写入转发脚本到 ~/.agentdock/"))
        lines.append(L("只增删 AgentDock 自己的条目，你已有的配置不会改动；可以随时在「接入 Agent」页断开。"))
        return lines.joined(separator: "\n")
    }

    var detail: String {
        [hooks != nil ? L("会话状态") : nil, mcp != nil ? L("进度汇报") : nil].compactMap { $0 }.joined(separator: " + ")
    }
}

enum CustomAgents {
    static var storeURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agentdock/custom-agents.json")
    }

    private static var cache: [CustomAgent]?

    static var all: [CustomAgent] {
        if let cache { return cache }
        let list = (try? Data(contentsOf: storeURL)).flatMap { try? JSONDecoder().decode([CustomAgent].self, from: $0) } ?? []
        cache = list
        return list
    }

    static func agent(id: String) -> CustomAgent? { all.first { $0.id == id } }
    static func agent(name: String) -> CustomAgent? { all.first { $0.name == name } }

    private static func save(_ list: [CustomAgent]) throws {
        try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(list).write(to: storeURL, options: .atomic)
        cache = list
    }

    static func slug(_ name: String) -> String {
        let s = name.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }
        return String(s).split(separator: "-").joined(separator: "-")
    }

    // MARK: - 解析与校验

    /// 命令行传进来的链接可能带中文、空格：只编码这些字符，已经是 %xx 的保持原样（URL(string:) 会把 % 也再编码一次）
    static func url(from string: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.insert(charactersIn: "%#")
        return string.addingPercentEncoding(withAllowedCharacters: allowed).flatMap { URL(string: $0, encodingInvalidCharacters: false) }
    }

    /// 从 agentdock://connect?... 解析；参数不合规就抛出说明
    static func parse(_ url: URL) throws -> CustomAgent {
        guard url.scheme == "agentdock", url.host == "connect" else { throw err(L("不认识的链接：{0}", url.absoluteString)) }
        let q = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .compactMap { item in item.value.map { (item.name, decodeAgain($0)) } }) { a, _ in a }
        return try make(name: q["name"] ?? "", id: q["id"], hooks: q["hooks"], mcp: q["mcp"], rules: q["rules"], app: q["app"])
    }

    /// 链接里有中文时，open 命令会把 % 再编码一次（%20 → %2520），解码后还剩 %xx 就再解一次
    private static func decodeAgain(_ v: String) -> String {
        guard v.range(of: "%[0-9A-Fa-f]{2}", options: .regularExpression) != nil else { return v }
        return v.removingPercentEncoding ?? v
    }

    static func make(name rawName: String, id rawID: String?, hooks: String?, mcp: String?, rules: String?, app: String?) throws -> CustomAgent {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 40 else { throw err(L("名字不能为空，最长 40 个字")) }
        let id = slug((rawID?.isEmpty == false ? rawID! : name))
        guard !id.isEmpty, id.count <= 32 else { throw err(L("没法从「{0}」生成英文短名，请加一个 id 参数（英文字母、数字、短横线）", name)) }
        guard AgentKind(rawValue: id) == nil, !["vscode", "agentdock"].contains(id) else {
            throw err(L("「{0}」是 AgentDock 内置支持的 agent，请直接在「接入 Agent」页接入，或换一个 id", id))
        }
        let hooks = try path(hooks, ext: ["json"], what: "hooks")
        let mcp = try path(mcp, ext: ["json", "toml"], what: "mcp")
        let rules = try path(rules, ext: ["md"], what: "rules")
        guard hooks != nil || mcp != nil else { throw err(L("hooks 和 mcp 至少要给一个配置文件路径")) }
        let app = app?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        return CustomAgent(id: id, name: name, hooks: hooks, mcp: mcp, rules: rules, app: app)
    }

    /// 只允许家目录里、指定扩展名的文件，不允许 ..，也不碰 AgentDock 自己的目录
    private static func path(_ raw: String?, ext: [String], what: String) throws -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let expanded = raw.hasPrefix("~/") ? home + raw.dropFirst(1) : raw
        guard expanded.hasPrefix("/") else { throw err(L("{0} 要写完整路径（/ 或 ~/ 开头）：{1}", what, raw)) }
        let comps = expanded.split(separator: "/")
        guard !comps.contains(".."), !comps.contains(".") else { throw err(L("{0} 路径里不能有 .. ：{1}", what, raw)) }
        let standard = URL(fileURLWithPath: expanded).standardizedFileURL.path
        guard standard.hasPrefix(home + "/") else { throw err(L("{0} 只能是你家目录里的文件：{1}", what, raw)) }
        guard !standard.hasPrefix(home + "/.agentdock/") else { throw err(L("{0} 不能指向 AgentDock 自己的目录", what)) }
        guard ext.contains(URL(fileURLWithPath: standard).pathExtension.lowercased()) else {
            throw err(L("{0} 必须是 .{1}文件：{2}", what, ext.joined(separator: " / ."), raw))
        }
        return standard
    }

    // MARK: - 状态

    static func hooksConnected(_ a: CustomAgent) -> Bool {
        guard let url = a.hooksURL, let hooks = (try? JSONHooks.read(url))?["hooks"] as? [String: Any] else { return false }
        return CustomAgent.events.allSatisfy { JSONHooks.contains(hooks[$0]) }
    }

    static func mcpConnected(_ a: CustomAgent) -> Bool {
        guard let url = a.mcpURL else { return false }
        if url.pathExtension == "toml" {
            return ((try? String(contentsOf: url, encoding: .utf8)) ?? "").contains("[mcp_servers.\(MCPInstaller.serverName)]")
        }
        return ((try? JSONHooks.read(url))?["mcpServers"] as? [String: Any])?[MCPInstaller.serverName] != nil
    }

    // MARK: - 接入 / 断开

    /// 返回各文件的备份位置
    @discardableResult
    static func connect(_ a: CustomAgent) throws -> [URL] {
        var backups: [URL] = []
        // 同一个 id 之前登记过、改了文件路径：先把旧文件里我们的条目撤掉
        if let old = agent(id: a.id), old != a { backups += (try? removeEntries(old, keepingFilesOf: a)) ?? [] }
        try HookInstaller.installScript()
        if let url = a.hooksURL {
            if let b = try JSONHooks.update(url, events: CustomAgent.events, install: true, group: { event in
                var g: [String: Any] = ["hooks": [["type": "command", "command": a.hookCommand, "timeout": 5]]]
                if event == "PreToolUse" || event == "PostToolUse" { g["matcher"] = "*" }
                return g
            }) { backups.append(b) }
        }
        if let url = a.mcpURL {
            try MCPInstaller.installLauncher()
            let b: URL?
            if url.pathExtension == "toml" {
                b = try TOMLBlock.update(url, marker: "agentdock-mcp", block: """
                [mcp_servers.\(MCPInstaller.serverName)]
                command = "\(MCPInstaller.launcherURL.path)"
                args = ["\(a.id)"]
                """)
            } else {
                b = try MCPInstaller.setJSONServer(url, entry: ["command": MCPInstaller.launcherURL.path, "args": [a.id]])
            }
            if let b { backups.append(b) }
        }
        if let url = a.rulesURL, let b = try TOMLBlock.update(url, marker: "agentdock-mcp", block: MCPInstaller.rule, markdown: true) {
            backups.append(b)
        }
        try save(all.filter { $0.id != a.id } + [a])
        return backups
    }

    @discardableResult
    static func disconnect(_ a: CustomAgent) throws -> [URL] {
        let backups = try removeEntries(a, keepingFilesOf: nil)
        try save(all.filter { $0.id != a.id })
        return backups
    }

    private static func removeEntries(_ a: CustomAgent, keepingFilesOf next: CustomAgent?) throws -> [URL] {
        var backups: [URL] = []
        if let url = a.hooksURL, url != next?.hooksURL, FileManager.default.fileExists(atPath: url.path),
           let b = try JSONHooks.update(url, events: CustomAgent.events, install: false, group: { _ in [:] }) {
            backups.append(b)
        }
        if let url = a.mcpURL, url != next?.mcpURL, FileManager.default.fileExists(atPath: url.path) {
            let b = url.pathExtension == "toml"
                ? try TOMLBlock.update(url, marker: "agentdock-mcp", block: nil)
                : try MCPInstaller.setJSONServer(url, entry: nil)
            if let b { backups.append(b) }
        }
        if let url = a.rulesURL, url != next?.rulesURL, FileManager.default.fileExists(atPath: url.path),
           let b = try TOMLBlock.update(url, marker: "agentdock-mcp", block: nil, markdown: true) {
            backups.append(b)
        }
        return backups
    }

    // MARK: - 打开 agentdock:// 链接

    @MainActor
    static func handle(_ url: URL) {
        NSApp.activate(ignoringOtherApps: true)
        let agent: CustomAgent
        do { agent = try parse(url) } catch {
            show(L("没法接入"), error.localizedDescription)
            return
        }
        let exists = self.agent(id: agent.id) != nil
        let confirm = NSAlert()
        confirm.messageText = exists ? L("更新「{0}」的接入？", agent.name) : L("接入「{0}」将会：", agent.name)
        confirm.informativeText = agent.summary + L("\n\n这个请求来自一个 agentdock:// 链接。不是你自己发起的就点取消。")
        confirm.addButton(withTitle: L("允许并接入"))
        confirm.addButton(withTitle: L("取消"))
        guard confirm.runModal() == .alertFirstButtonReturn else { return }
        do {
            let backups = try connect(agent)
            NotificationCenter.default.post(name: .agentDockConnectionsChanged, object: nil)
            show(L("已接入 {0}", agent.name), L("新开的会话会出现在 AgentDock 里。")
                 + (backups.isEmpty ? "" : L("\n原配置已备份到：\n") + backups.map(\.path).joined(separator: "\n")))
        } catch {
            show(L("接入失败"), error.localizedDescription)
        }
    }

    @MainActor
    private static func show(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    private static func err(_ msg: String) -> NSError {
        NSError(domain: "AgentDock", code: 5, userInfo: [NSLocalizedDescriptionKey: msg])
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
