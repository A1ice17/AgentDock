import AppKit
import SwiftUI
import UserNotifications

@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [String: AgentSession] = [:]
    @Published private(set) var receivedAnyEvent = false
    @Published private(set) var menuBarImage = NSImage()
    /// 所有 agent 的最近动态（新的在前）
    @Published private(set) var feed: [FeedItem] = []
    /// 今天完成的轮次 / 改动过的文件
    @Published private(set) var todayCompleted = 0
    @Published private(set) var todayFiles: Set<String> = []
    /// 今天每个事件的时间，用来画主页底部的活跃度波形
    @Published private(set) var eventTimes: [Date] = []
    private var today = Calendar.current.startOfDay(for: Date())

    private var cleanupTimer: Timer?
    private var hopTimer: Timer?
    private var hopUp = false
    /// 挂着等结果的权限请求：会话 id → 回复
    private var decisionReplies: [String: @Sendable (Data?) -> Void] = [:]
    private var decisionTokens: [String: UUID] = [:]
    /// 已接入的 agent（读配置文件有开销，缓存起来，接入状态变化时刷新）
    @Published private(set) var connectedAgents: [AgentKind] = AgentKind.connected
    /// 弹窗：会话进入「等你」或「完成」时通知 PopupController
    var onAlert: ((PopupAlert) -> Void)?

    /// 在 AgentDock 里等你批准多久，超时交回终端。上限 30 秒：hook 脚本那边最多等 35 秒
    static var decisionWait: TimeInterval {
        TimeInterval(min(30, max(10, UserDefaults.standard.integer(forKey: Prefs.decisionWait))))
    }

    init() {
        NotificationCenter.default.addObserver(forName: .agentDockConnectionsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.connectedAgents = AgentKind.connected
                self?.renderMenuBarImage()
            }
        }
        renderMenuBarImage()
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.cleanup() }
        }
    }

    // MARK: - 分组

    var waiting: [AgentSession] { sorted(.waiting) }
    var working: [AgentSession] { sorted(.working) }
    var finished: [AgentSession] {
        sessions.values.filter { $0.status == .done || $0.status == .idle }
            .sorted { $0.lastEventAt > $1.lastEventAt }
    }

    var all: [AgentSession] { waiting + working + finished }

    private func sorted(_ status: SessionStatus) -> [AgentSession] {
        sessions.values.filter { $0.status == status }.sorted { $0.statusSince < $1.statusSince }
    }

    // MARK: - 事件处理

    func ingest(_ raw: [String: Any], headers: [String: String]) {
        let agentKey = (headers["x-agentdock-agent"] ?? "claude").lowercased()
        switch agentKey {
        case "antigravity":
            guard let translated = translateAntigravity(raw) else { return }
            ingestOne(translated, agentKey: agentKey, headers: headers)
        case "cursor":
            for e in Self.translateCursor(raw) { ingestOne(e, agentKey: agentKey, headers: headers) }
        default:
            ingestOne(raw, agentKey: agentKey, headers: headers)
        }
    }

    private func ingestOne(_ json: [String: Any], agentKey: String, headers: [String: String]) {
        let agent = AgentKind.from(header: agentKey)
        let known = AgentKind(rawValue: agentKey)
        // 不在列表里的 agent（通过 MCP 通用接入，比如 Cursor）用它自己报的名字
        let displayName = known?.displayName ?? CustomAgents.agent(id: agentKey)?.name ?? (json["agent_name"] as? String) ?? MCPServer.identify(agentKey).1
        guard let rawEvent = json["hook_event_name"] as? String,
              let rawSid = json["session_id"] as? String else { return }
        let event = Self.normalize(event: rawEvent, agent: agent)
        // 不同 agent 的会话 id 可能撞车，加上前缀区分
        var sid = agentKey == "claude" ? rawSid : "\(agentKey):\(rawSid)"
        // MCP 汇报：同一个 agent、同一个目录下已有（hook 建的）会话，就合并进去，不另开一条
        if event == "AgentDockReport", sessions[sid] == nil, let existing = mergeTarget(agentName: displayName, cwd: json["cwd"] as? String) {
            sid = existing
        }
        receivedAnyEvent = true
        rollDayIfNeeded()
        eventTimes.append(Date())
        if eventTimes.count > 5000 { eventTimes.removeFirst(eventTimes.count - 5000) }
        if ProcessInfo.processInfo.environment["AGENTDOCK_DEBUG"] != nil {
            NSLog("AgentDock event: \(agentKey) \(rawEvent)->\(event) session=\(rawSid.prefix(8))->\(sid.suffix(8)) cwd=\(json["cwd"] as? String ?? "-") tool=\(json["tool_name"] as? String ?? "-")")
        }

        // 有新动静说明权限请求已经在别处处理掉了，挂着的 hook 交回去
        if event != "PermissionRequest", decisionReplies[sid] != nil {
            releaseDecision(sid, body: nil)
        }

        if event == "SessionEnd" {
            sessions[sid] = nil
            renderMenuBarImage()
            return
        }

        let cwd = json["cwd"] as? String ?? "~"
        var s = sessions[sid] ?? AgentSession(id: sid, agentName: displayName, cwd: cwd)
        let previous = s.status
        s.cwd = cwd
        s.lastEventAt = Date()
        if let term = headers["x-agentdock-term"], !term.isEmpty { s.terminal = term }

        let tool = json["tool_name"] as? String ?? ""
        let input = json["tool_input"] as? [String: Any] ?? [:]

        // agent 调用 AgentDock 自己的汇报工具时，hook 也会报一次「调用工具」，不算一步、不覆盖当前动作
        if (event == "PreToolUse" || event == "PostToolUse"), tool.contains(MCPServer.toolName) {
            sessions[sid] = s
            return
        }

        switch event {
        case "AgentDockReport":
            applyReport(json, to: &s)

        case "SessionStart":
            if s.status != .working { setStatus(&s, .idle) }

        case "UserPromptSubmit":
            s.task = (json["prompt"] as? String).map(Self.firstLine)
            s.turnStartedAt = Date()
            s.editedFiles = []
            s.toolCount = 0
            s.reportedDone = nil
            s.reportedTotal = nil
            s.activity = L("思考中")
            s.waitingMessage = nil
            s.log(.prompt, s.task ?? L("新任务"))
            post(s, .started, L("开始：") + (s.task ?? L("新任务")))
            setStatus(&s, .working)

        case "PreToolUse":
            s.activity = Self.describe(tool: tool, input: input)
            s.log(.tool, s.activity ?? tool)
            s.toolCount += 1
            s.waitingMessage = nil
            setStatus(&s, .working)

        case "PostToolUse":
            for path in Self.editedPaths(tool: tool, input: input, cwd: cwd) {
                s.editedFiles.insert(path)
                todayFiles.insert(path)
                post(s, .edited, L("改完 ") + ((path as NSString).lastPathComponent))
            }
            if s.status == .waiting { s.waitingMessage = nil; setStatus(&s, .working) }

        case "PermissionResult":
            // Kimi：权限请求已处理
            if s.status == .waiting { s.waitingMessage = nil; setStatus(&s, .working) }

        case "PermissionRequest":
            s.waitingMessage = L("想{0}", Self.describe(tool: tool, input: input))
            s.waitingCommand = Self.commandText(tool: tool, input: input)
            s.log(.waiting, L("等你批准：") + Self.describe(tool: tool, input: input))
            post(s, .waiting, L("请求批准：") + Self.describe(tool: tool, input: input))
            setStatus(&s, .waiting)

        case "Notification":
            let message = json["message"] as? String ?? ""
            let type = json["notification_type"] as? String ?? ""
            if type == "idle_prompt" || message.localizedCaseInsensitiveContains("waiting for your input") {
                // 已经停下等你下一条指令，不算紧急
                if s.status == .working { setStatus(&s, .done) }
            } else {
                if s.waitingMessage == nil {
                    s.waitingMessage = Self.translate(message)
                    s.log(.waiting, s.waitingMessage ?? L("等待你的操作"))
                    post(s, .waiting, s.waitingMessage ?? L("等待你的操作"))
                }
                setStatus(&s, .waiting)
            }

        case "Stop":
            if s.status != .done {
                s.log(.done, L("本轮完成"))
                todayCompleted += 1
                let files = s.editedFiles.isEmpty ? "" : L("，改了 {0} 个文件", s.editedFiles.count)
                post(s, .done, L("完成") + files)
            }
            s.activity = nil
            s.waitingMessage = nil
            setStatus(&s, .done)

        default:
            break
        }

        if s.status != .waiting { s.waitingCommand = nil; s.canDecide = false }
        sessions[sid] = s
        alertIfNeeded(from: previous, session: s)
        renderMenuBarImage()
    }

    // MARK: - Antigravity

    /// 每个对话上一次见到的用户输入；PreInvocation 每次调用模型前都会触发，输入变了才算新一轮
    private var antigravityLastInput: [String: String] = [:]

    /// Antigravity 的 hook 数据是驼峰写法（hookEventName / conversationId / toolCall{name,args}），
    /// 工具名和参数名也不同，这里转成和 Claude Code 一样的格式。返回 nil 表示这条不用处理。
    private func translateAntigravity(_ p: [String: Any]) -> [String: Any]? {
        guard let event = p["hookEventName"] as? String, let cid = p["conversationId"] as? String else { return nil }
        var out: [String: Any] = ["session_id": cid]
        out["cwd"] = (p["cwd"] as? String) ?? (p["workspacePaths"] as? [String])?.first
        let input = p["lastUserInput"] as? String ?? ""

        switch event {
        case "PreInvocation":
            guard !input.isEmpty, antigravityLastInput[cid] != input else { return nil }
            antigravityLastInput[cid] = input
            out["hook_event_name"] = "UserPromptSubmit"
            out["prompt"] = input
        case "PreToolUse", "PostToolUse":
            let call = p["toolCall"] as? [String: Any] ?? [:]
            let name = (call["name"] as? String ?? "").lowercased()
            var args: [String: Any] = [:]
            for (k, v) in call["args"] as? [String: Any] ?? [:] {
                switch k {
                case "CommandLine": args["command"] = v
                case "TargetFile", "AbsolutePath", "File", "FilePath": args["file_path"] = v
                case "Query", "SearchQuery": args["query"] = v; args["pattern"] = v
                case "Url", "URL": args["url"] = v
                default: args[k.prefix(1).lowercased() + k.dropFirst()] = v
                }
            }
            // 它向用户提问 / 请你看一下：当成「需要你」
            if event == "PreToolUse", name == "ask_question" || name == "notify_user" {
                out["hook_event_name"] = "Notification"
                out["message"] = args.values.compactMap { $0 as? String }.first ?? L("等你回复")
                return out
            }
            let mapped: [String: String] = [
                "run_command": "Bash", "shell_exec": "Bash", "view_file": "Read", "view_file_outline": "Read",
                "view_code_item": "Read", "write_to_file": "Write", "write_blob": "Write", "file_change": "Edit",
                "code_action": "Edit", "propose_code": "Edit", "edit_notebook": "NotebookEdit", "grep_search": "Grep",
                "find": "Glob", "list_directory": "Glob", "read_url_content": "WebFetch", "search_web": "WebSearch",
                "invoke_subagent": "Task", "browser_subagent": "Task",
            ]
            out["hook_event_name"] = event
            // MCP 工具统一叫 mcp_tool，真名在参数里；是我们自己的汇报工具时标出来，后面不计步
            if name == "mcp_tool", args.values.contains(where: { ($0 as? String)?.contains(MCPServer.toolName) == true }) {
                out["tool_name"] = "mcp__agentdock__" + MCPServer.toolName
                return out
            }
            out["tool_name"] = name.hasPrefix("browser_") ? L("浏览器") : (mapped[name] ?? name)
            out["tool_input"] = args
        case "SessionStart", "Stop":
            out["hook_event_name"] = event
            if event == "Stop" { antigravityLastInput[cid] = input }
        default:
            return nil
        }
        return out
    }

    // MARK: - Cursor

    /// Cursor 的事件名是小驼峰、会话 id 叫 conversation_id、目录在 workspace_roots 里。
    /// 我们只用事后的 postToolUse（不碰它的批准流程），所以一条拆成「在做什么」+「做完了」两条。
    static func translateCursor(_ p: [String: Any]) -> [[String: Any]] {
        guard let event = p["hook_event_name"] as? String,
              let sid = (p["conversation_id"] as? String) ?? (p["session_id"] as? String) else { return [] }
        var base: [String: Any] = ["session_id": sid]
        base["cwd"] = (p["cwd"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (p["workspace_roots"] as? [String])?.first
        func with(_ name: String, _ extra: [String: Any] = [:]) -> [String: Any] {
            base.merging(extra) { $1 }.merging(["hook_event_name": name]) { $1 }
        }
        switch event {
        case "sessionStart": return [with("SessionStart")]
        case "beforeSubmitPrompt": return [with("UserPromptSubmit", ["prompt": p["prompt"] as? String ?? ""])]
        case "postToolUse", "postToolUseFailure":
            var input = p["tool_input"] as? [String: Any] ?? [:]
            if input.isEmpty, let s = p["tool_input"] as? String,
               let obj = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] { input = obj }
            let tool = ["tool_name": p["tool_name"] as? String ?? "", "tool_input": input] as [String: Any]
            return [with("PreToolUse", tool), with("PostToolUse", tool)]
        case "stop": return [with("Stop")]
        case "sessionEnd": return [with("SessionEnd")]
        default: return []
        }
    }

    // MARK: - MCP 通用接入的汇报

    private func mergeTarget(agentName: String, cwd: String?) -> String? {
        guard let cwd else { return nil }
        let recent = Date().addingTimeInterval(-2 * 3600)
        return sessions.values
            .filter { $0.agentName == agentName && $0.cwd == cwd && $0.lastEventAt > recent }
            .sorted { ($0.status == .working || $0.status == .waiting ? 0 : 1, -$0.lastEventAt.timeIntervalSince1970)
                    < ($1.status == .working || $1.status == .waiting ? 0 : 1, -$1.lastEventAt.timeIntervalSince1970) }
            .first?.id
    }

    private func applyReport(_ json: [String: Any], to s: inout AgentSession) {
        let step = (json["step"] as? String).map(Self.firstLine)
        if let task = json["task"] as? String, !task.isEmpty {
            if s.task != Self.firstLine(task) {
                s.task = Self.firstLine(task)
                post(s, .started, L("开始：") + (s.task ?? ""))
            }
            if s.turnStartedAt == nil || s.status == .done || s.status == .idle { s.turnStartedAt = Date() }
        }
        let done = (json["done"] as? Int) ?? (json["done"] as? Double).map(Int.init)
        let total = (json["total"] as? Int) ?? (json["total"] as? Double).map(Int.init)
        if let total, total > 0 { s.reportedTotal = total; s.reportedDone = min(max(done ?? 0, 0), total) }
        else if let done { s.reportedDone = done }

        switch json["status"] as? String ?? "working" {
        case "waiting":
            s.waitingMessage = (json["message"] as? String).map(Self.firstLine) ?? step ?? L("等你回复")
            s.log(.waiting, s.waitingMessage ?? "")
            post(s, .waiting, s.waitingMessage ?? "")
            setStatus(&s, .waiting)
        case "done":
            if s.status != .done {
                s.log(.done, step ?? L("本轮完成"))
                todayCompleted += 1
                post(s, .done, L("完成") + (step.map { L("：") + $0 } ?? ""))
            }
            if let total = s.reportedTotal { s.reportedDone = total }
            s.activity = nil
            s.waitingMessage = nil
            setStatus(&s, .done)
        default:
            if let step { s.activity = step; s.log(.tool, step) }
            if s.status != .waiting || s.canDecide == false { s.waitingMessage = nil; setStatus(&s, .working) }
        }
    }

    // MARK: - 在 AgentDock 里批准 / 拒绝

    /// hook 脚本把 PermissionRequest 发到 /decide 并挂着等，30 秒内没处理就交回终端
    func requestDecision(_ json: [String: Any], headers: [String: String], token: UUID, reply: @escaping @Sendable (Data?) -> Void) {
        let agent = AgentKind.from(header: headers["x-agentdock-agent"])
        guard let rawSid = json["session_id"] as? String else { reply(nil); return }
        let sid = agent == .claude ? rawSid : "\(agent.rawValue):\(rawSid)"
        if decisionReplies[sid] != nil { releaseDecision(sid, body: nil) }
        ingest(json, headers: headers)
        guard var s = sessions[sid], s.status == .waiting else { reply(nil); return }
        decisionReplies[sid] = reply
        decisionTokens[sid] = token
        s.canDecide = true
        sessions[sid] = s
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.decisionWait) { [weak self] in
            self?.releaseDecision(sid, body: nil)
        }
    }

    /// hook 在我们回答前断开：用户已经在 agent 自己的界面里批准 / 拒绝了，收起「需要你」
    func decisionHandledElsewhere(_ token: UUID) {
        guard let sid = decisionTokens.first(where: { $0.value == token })?.key else { return }
        decisionTokens[sid] = nil
        decisionReplies[sid] = nil
        guard var s = sessions[sid], s.status == .waiting else { return }
        s.log(.tool, L("已在 {0} 里处理", s.agentName))
        s.waitingMessage = nil; s.waitingCommand = nil; s.canDecide = false
        setStatus(&s, .working)
        sessions[sid] = s
        renderMenuBarImage()
    }

    enum Decision { case allow, deny, terminal }

    func decide(_ sid: String, _ decision: Decision) {
        guard var s = sessions[sid] else { return }
        switch decision {
        case .allow:
            releaseDecision(sid, body: Self.decisionBody(allow: true))
            s.log(.tool, L("已在 AgentDock 批准"))
            post(s, .started, L("已批准：") + (s.waitingCommand ?? s.waitingMessage ?? ""))
            s.waitingMessage = nil; s.waitingCommand = nil; s.canDecide = false
            setStatus(&s, .working)
        case .deny:
            releaseDecision(sid, body: Self.decisionBody(allow: false))
            s.log(.tool, L("已在 AgentDock 拒绝"))
            s.waitingMessage = nil; s.waitingCommand = nil; s.canDecide = false
            setStatus(&s, .working)
        case .terminal:
            releaseDecision(sid, body: nil)
            s.canDecide = false
            TerminalLauncher.activate(s.terminal)
        }
        sessions[sid] = s
        renderMenuBarImage()
    }

    private func releaseDecision(_ sid: String, body: Data?) {
        decisionTokens[sid] = nil
        guard let reply = decisionReplies.removeValue(forKey: sid) else { return }
        reply(body)
        if body == nil, var s = sessions[sid], s.canDecide {
            s.canDecide = false
            sessions[sid] = s
        }
    }

    private static func decisionBody(allow: Bool) -> Data {
        var decision: [String: Any] = ["behavior": allow ? "allow" : "deny"]
        if !allow { decision["message"] = L("用户在 AgentDock 里拒绝了这个操作。") }
        let obj: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        return (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
    }

    static func commandText(tool: String, input: [String: Any]) -> String? {
        if let c = input["command"] as? String { return c }
        if let c = input["command"] as? [String] { return c.joined(separator: " ") }
        if let c = input["cmd"] as? String { return c }
        if let p = pathValue(input) { return p }
        return nil
    }

    private func post(_ s: AgentSession, _ kind: FeedItem.Kind, _ text: String) {
        feed.insert(FeedItem(time: Date(), agentName: s.agentName, project: s.project, kind: kind, text: text), at: 0)
        if feed.count > 100 { feed.removeLast(feed.count - 100) }
    }

    private func rollDayIfNeeded() {
        let start = Calendar.current.startOfDay(for: Date())
        guard start != today else { return }
        today = start
        todayCompleted = 0
        todayFiles = []
        eventTimes = []
    }

    func dismiss(_ id: String) {
        releaseDecision(id, body: nil)
        sessions[id] = nil
        renderMenuBarImage()
    }

    private func setStatus(_ s: inout AgentSession, _ status: SessionStatus) {
        if s.status != status {
            s.status = status
            s.statusSince = Date()
        }
    }

    private func cleanup() {
        let cutoff = Date().addingTimeInterval(-3 * 3600)
        let stale = sessions.values.filter { $0.lastEventAt < cutoff }.map(\.id)
        guard !stale.isEmpty else { return }
        stale.forEach { releaseDecision($0, body: nil); sessions[$0] = nil }
        renderMenuBarImage()
    }

    // MARK: - 弹窗（菜单栏下方的卡片 / 完成横幅）

    /// 提醒方式看设置：AgentDock 弹窗 / 系统通知 / 不弹（提示音单独设置）；「完成」可以单独关掉
    private func alertIfNeeded(from previous: SessionStatus, session s: AgentSession) {
        let defaults = UserDefaults.standard
        let style = AlertStyle(rawValue: defaults.string(forKey: Prefs.alertStyle) ?? "") ?? .popup
        if s.status == .waiting, previous != .waiting {
            // 权限请求（有具体命令 / 工具要你批准）用单独的音效
            Sounds.play(s.waitingCommand != nil ? .approval : .waiting)
            switch style {
            case .popup: onAlert?(.waiting(s.id))
            case .system: notifyIfNeeded(from: previous, session: s)
            case .none: break
            }
        } else if s.status == .done, previous == .working, defaults.bool(forKey: Prefs.alertOnDone),
                  let started = s.turnStartedAt, Date().timeIntervalSince(started) > 15 {
            Sounds.play(.done)
            switch style {
            case .popup: onAlert?(.done(s.id))
            case .system: notifyIfNeeded(from: previous, session: s)
            case .none: break
            }
        }
    }

    /// 清掉已完成 / 空闲的会话和动态记录（设置页「清空记录」）
    func clearHistory() {
        finished.forEach { sessions[$0.id] = nil }
        feed = []
        eventTimes = []
        renderMenuBarImage()
    }

    // MARK: - 系统通知（设置里选了「系统通知」时用）

    func notifyIfNeeded(from previous: SessionStatus, session s: AgentSession) {
        let content = UNMutableNotificationContent()
        if s.status == .waiting, previous != .waiting {
            content.title = L("{0} 需要你确认", s.agentName)
            content.body = L("{0}：{1}", s.project, s.waitingMessage ?? L("等待你的操作"))
        } else if s.status == .done, previous == .working,
                  let started = s.turnStartedAt, Date().timeIntervalSince(started) > 15 {
            content.title = L("{0} 完成了", s.agentName)
            let files = s.editedFiles.isEmpty ? "" : L(" · 改了 {0} 个文件", s.editedFiles.count)
            content.body = L("{0}：{1}{2}", s.project, s.task ?? L("本轮任务"), files)
        } else {
            return
        }
        content.userInfo = ["terminal": s.terminal ?? ""]
        let request = UNNotificationRequest(identifier: "\(s.id)-\(Date().timeIntervalSince1970)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - 菜单栏图标

    /// 菜单栏里要显示的 agent：已接入的 + 有会话的，最多 4 个
    var menuBarAgents: [AgentKind] {
        var list = connectedAgents
        for s in sessions.values {
            if let a = AgentKind.allCases.first(where: { $0.displayName == s.agentName }), !list.contains(a) { list.append(a) }
        }
        if list.isEmpty { list = [.claude] }
        let rank: (SessionStatus) -> Int = { $0 == .waiting ? 0 : ($0 == .working ? 1 : 2) }
        list = list.enumerated().sorted { (rank(status(of: $0.element)), $0.offset) < (rank(status(of: $1.element)), $1.offset) }.map(\.element)
        return Array(list.prefix(4))
    }

    func status(of agent: AgentKind) -> SessionStatus {
        let mine = sessions.values.filter { $0.agentName == agent.displayName }
        if mine.contains(where: { $0.status == .waiting }) { return .waiting }
        if mine.contains(where: { $0.status == .working }) { return .working }
        return .idle
    }

    private func renderMenuBarImage() {
        // 有会话等你时，那个 logo 每 0.5 秒跳一下
        if waiting.isEmpty {
            hopTimer?.invalidate(); hopTimer = nil; hopUp = false
        } else if hopTimer == nil {
            hopTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.hopUp.toggle()
                    self.drawMenuBar()
                }
            }
        }
        drawMenuBar()
    }

    private func drawMenuBar() {
        let view = MenuBarLabel(agents: menuBarAgents.map { ($0.displayName, status(of: $0)) },
                                waitingCount: waiting.count, hopUp: hopUp)
        let renderer = ImageRenderer(content: view)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        if let image = renderer.nsImage {
            image.isTemplate = false
            menuBarImage = image
        }
    }

    // MARK: - 文案

    static func firstLine(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return line.count > 80 ? String(line.prefix(80)) + "…" : line
    }

    /// 把各家的事件名统一成 Claude Code 的叫法
    static func normalize(event: String, agent: AgentKind) -> String {
        switch event {
        case "BeforeAgent": return "UserPromptSubmit"      // Gemini
        case "BeforeTool": return "PreToolUse"
        case "AfterTool": return "PostToolUse"
        case "AfterAgent": return "Stop"
        case "StopFailure": return "Stop"                  // Kimi
        case "PostToolUseFailure": return "PostToolUse"
        default: return event
        }
    }

    private static func pathValue(_ input: [String: Any]) -> String? {
        for key in ["file_path", "path", "absolute_path", "notebook_path", "filePath", "target_file"] {
            if let v = input[key] as? String, !v.isEmpty { return v }
        }
        return nil
    }

    /// apply_patch（Codex）里改到的文件
    private static func patchFiles(_ input: [String: Any]) -> [String] {
        let texts = input.values.compactMap { $0 as? String } + ((input["command"] as? [String]) ?? [])
        guard let patch = texts.first(where: { $0.contains("*** Begin Patch") }) else { return [] }
        return patch.split(whereSeparator: \.isNewline).compactMap { line in
            for prefix in ["*** Update File: ", "*** Add File: "] where line.hasPrefix(prefix) {
                return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            }
            return nil
        }
    }

    /// 这次工具调用改了哪些文件（兼容各家的工具名）
    static func editedPaths(tool: String, input: [String: Any], cwd: String) -> [String] {
        func absolute(_ p: String) -> String { p.hasPrefix("/") ? p : (cwd as NSString).appendingPathComponent(p) }
        let patched = patchFiles(input)
        if !patched.isEmpty { return patched.map(absolute) }
        let t = tool.lowercased()
        let isEdit = ["edit", "write", "replace", "patch", "create"].contains { t.contains($0) } && !t.contains("todo")
        guard isEdit, let path = pathValue(input) else { return [] }
        return [absolute(path)]
    }

    static func describe(tool: String, input: [String: Any]) -> String {
        func file() -> String {
            (pathValue(input) ?? "").split(separator: "/").last.map(String.init) ?? ""
        }
        func clip(_ s: String, _ n: Int = 48) -> String {
            let one = firstLine(s)
            return one.count > n ? String(one.prefix(n)) + "…" : one
        }
        let command = (input["command"] as? String) ?? (input["command"] as? [String])?.joined(separator: " ") ?? (input["cmd"] as? String)
        let t = tool.lowercased()
        if !patchFiles(input).isEmpty {
            return L("编辑 ") + patchFiles(input).map { ($0 as NSString).lastPathComponent }.joined(separator: L("、"))
        }
        if ["bash", "shell", "run_shell_command", "exec_command", "local_shell", "exec"].contains(t), let command {
            return L("运行 ") + clip(command)
        }
        switch t {
        case "edit", "multiedit", "replace", "strreplacefile", "str_replace", "edit_file": return L("编辑 ") + file()
        case "write", "write_file", "writefile", "create_file": return L("写入 ") + file()
        case "notebookedit": return L("编辑 ") + file()
        case "read", "read_file", "readfile", "read_many_files": return L("读取 ") + file()
        case "grep", "search_file_content", "grepfiles": return L("搜索 ") + clip(input["pattern"] as? String ?? "", 32)
        case "glob", "list_directory", "ls", "globfiles": return L("查找文件 ") + clip((input["pattern"] ?? input["path"]) as? String ?? "", 32)
        case "webfetch", "web_fetch", "fetchurl": return L("读取网页")
        case "websearch", "web_search", "google_web_search", "searchweb": return L("搜索网页 ") + clip(input["query"] as? String ?? "", 32)
        case "task", "agent": return L("派出子 agent")
        case "todowrite", "write_todos", "settodolist", "update_plan": return L("更新待办清单")
        default:
            if tool.hasPrefix("mcp__") {
                return L("调用 ") + (tool.split(separator: "_").last.map(String.init) ?? tool)
            }
            return L("使用 ") + tool
        }
    }

    /// 把 Claude Code 的英文通知翻成短中文。
    static func translate(_ message: String) -> String {
        if let range = message.range(of: "permission to use ") {
            return L("需要你批准使用 ") + message[range.upperBound...]
        }
        if message.isEmpty { return L("等待你的操作") }
        return message
    }
}

// MARK: - 跳回终端

enum TerminalLauncher {
    private static let termProgramMap = [
        "Apple_Terminal": "com.apple.Terminal",
        "iTerm.app": "com.googlecode.iterm2",
        "vscode": "com.microsoft.VSCode",
        "ghostty": "com.mitchellh.ghostty",
        "WarpTerminal": "dev.warp.Warp-Stable",
        "WezTerm": "com.github.wez.wezterm",
    ]

    static func activate(_ terminal: String?) {
        guard let terminal, !terminal.isEmpty else { return }
        let bundleID = termProgramMap[terminal] ?? terminal
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?
            .activate(options: [.activateAllWindows])
    }
}

enum PopupAlert: Equatable {
    case waiting(String)
    case done(String)
}
