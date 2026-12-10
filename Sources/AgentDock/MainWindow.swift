import AppKit
import ServiceManagement
import SwiftUI

// MARK: - 窗口控制

/// 主窗口打开时 app 出现在程序坞和 ⌘Tab；关掉后回到只在菜单栏。
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let store: SessionStore
    private let floating: FloatingPanelController

    init(store: SessionStore, floating: FloatingPanelController) {
        self.store = store
        self.floating = floating
    }

    func show(page: MainPage) {
        show()
        NotificationCenter.default.post(name: .agentDockOpenPage, object: nil, userInfo: ["page": page])
    }

    func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 800),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "AgentDock"
            window.titlebarAppearsTransparent = true
            window.minSize = NSSize(width: 980, height: 640)
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            // 液态玻璃：窗口本身透明，背景由 SwiftUI 画（模糊桌面 + 黑色往下渐透明）
            window.isOpaque = false
            window.backgroundColor = .clear
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentViewController = NSHostingController(rootView: MainWindowView(store: store, floating: floating))
            window.setFrameAutosaveName("AgentDockMainWindow2")
            if window.frame.origin == .zero { window.center() }
            window.delegate = self
            self.window = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

// MARK: - 主界面

struct MainWindowView: View {
    @ObservedObject var store: SessionStore
    let floating: FloatingPanelController
    @AppStorage(AppLanguage.prefKey) private var language = AppLanguage.system.rawValue
    @State private var page: MainPage = {
        switch ProcessInfo.processInfo.environment["AGENTDOCK_DEBUG_PAGE"] {
        case "connect": .connect
        case "settings": .settings
        default: .home
        }
    }()

    var body: some View {
        HStack(spacing: 0) {
            AppSidebar(store: store, page: $page)
            Group {
                switch page {
                case .home: HomePage(store: store, page: $page)
                case .sessions: OverviewView(store: store, page: $page)
                case .session(let id):
                    if let session = store.sessions[id] {
                        SessionDetailView(session: session)
                    } else {
                        Placeholder(text: L("这个会话已经结束了"))
                    }
                case .connect: ConnectView()
                case .settings: SettingsView(store: store, floating: floating)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(HomePalette.window)
        }
        .background(LiquidGlass())
        .id(language)   // 换语言：整个界面按新语言重建，当前页面不变
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.15), value: page)
        .onReceive(NotificationCenter.default.publisher(for: .agentDockOpenPage)) { note in
            if let p = note.userInfo?["page"] as? MainPage { page = p }
        }
    }
}

private struct Placeholder: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PageHeader: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.text)
            Text(subtitle).font(.system(size: 13)).foregroundStyle(Theme.secondary)
        }
    }
}

// MARK: - 全部会话

private struct OverviewView: View {
    @ObservedObject var store: SessionStore
    @Binding var page: MainPage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(title: L("全部会话"),
                           subtitle: L("{0} 个会话 · {1} 个工作中 · {2} 个需要你", store.sessions.count, store.working.count, store.waiting.count))
                if store.sessions.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("还没有会话")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(HookInstaller.isConnected
                             ? L("已接入 Claude Code。在终端里新开一个 claude 会话，它会出现在这里。")
                             : L("还没接入 Claude Code。去左边的「接入 Agent」点一下接入。"))
                            .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                        ForEach(store.all) { session in
                            Button { page = .session(session.id) } label: { OverviewCard(session: session) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 28).padding(.top, 40).padding(.bottom, 28)
        }
    }
}

private struct OverviewCard: View {
    let session: AgentSession

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AgentLogo(agentName: session.agentName, size: 40, dimmed: session.status == .done || session.status == .idle)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(session.project).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                    Spacer()
                    StatusPill(status: session.status)
                }
                Text(session.task ?? L("还没有任务")).font(.system(size: 12)).foregroundStyle(Theme.text.opacity(0.85)).lineLimit(2)
                Text(line).font(.system(size: 11)).foregroundStyle(lineColor).lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(session.status == .waiting ? Color.white.opacity(0.06) : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(
            session.status == .waiting ? Theme.champagne.opacity(0.3) : Color.white.opacity(0.06), lineWidth: 1))
    }

    private var line: String {
        switch session.status {
        case .waiting: return session.waitingMessage ?? L("等你确认")
        case .working: return session.activity ?? L("工作中")
        case .done: return session.editedFiles.isEmpty ? L("本轮完成") : L("本轮完成 · 改了 {0} 个文件", session.editedFiles.count)
        case .idle: return L("空闲")
        }
    }
    private var lineColor: Color {
        switch session.status {
        case .waiting: return Theme.champagne
        case .working: return Theme.mint
        default: return Theme.secondary
        }
    }
}

struct StatusPill: View {
    let status: SessionStatus
    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(status == .waiting ? Color(white: 0.07) : color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(status == .waiting ? Theme.champagne : color.opacity(0.14)))
    }
    private var label: String {
        switch status { case .waiting: L("等你确认"); case .working: L("工作中"); case .done: L("已完成"); case .idle: L("空闲") }
    }
    private var color: Color {
        switch status { case .waiting: Theme.champagne; case .working: Theme.mint; default: Theme.secondary }
    }
}

// MARK: - 会话详情

private struct SessionDetailView: View {
    let session: AgentSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .center, spacing: 14) {
                    AgentLogo(agentName: session.agentName, size: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text("\(session.agentName) · \(session.project)").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.text)
                            StatusPill(status: session.status)
                        }
                        Text(session.cwd).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button { TerminalLauncher.activate(session.terminal) } label: {
                        Text(L("去终端")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(white: 0.07))
                            .padding(.horizontal, 16).frame(height: 32)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.primaryButton))
                    }
                    .buttonStyle(.plain)
                }

                if session.status == .waiting {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("需要你决定")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(session.waitingMessage ?? L("等待你的操作")).font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Theme.text.opacity(0.9)).textSelection(.enabled)
                        Text(L("请回到终端批准或拒绝。")).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                }

                HStack(spacing: 12) {
                    StatBox(title: L("当前任务"), value: session.task ?? "—", wide: true)
                    StatBox(title: L("改了文件"), value: L("{0} 个", session.editedFiles.count))
                    StatBox(title: L("调用工具"), value: L("{0} 次", session.toolCount))
                }

                if !session.editedFiles.isEmpty {
                    SectionTitle(L("本轮改过的文件"))
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(session.editedFiles.sorted(), id: \.self) { path in
                            Text(path.replacingOccurrences(of: session.cwd + "/", with: ""))
                                .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.text.opacity(0.85))
                                .textSelection(.enabled)
                        }
                    }
                }

                SectionTitle(L("活动记录"))
                if session.history.isEmpty {
                    Text(L("还没有活动")).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(session.history.reversed()) { entry in TimelineRow(entry: entry) }
                    }
                }
            }
            .padding(.horizontal, 28).padding(.top, 40).padding(.bottom, 28)
        }
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.tertiary)
    }
}

private struct StatBox: View {
    let title: String
    let value: String
    var wide = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.secondary)
            Text(value).font(.system(size: wide ? 13 : 18, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(2)
        }
        .padding(14)
        .frame(maxWidth: wide ? .infinity : 130, minHeight: 72, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
    }
}

private struct TimelineRow: View {
    let entry: ActivityEntry
    private static let formatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(Self.formatter.string(from: entry.time))
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.tertiary)
                .frame(width: 60, alignment: .leading)
            VStack(spacing: 0) {
                Circle().fill(dotColor).frame(width: 7, height: 7).padding(.top, 4)
                Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1).frame(maxHeight: .infinity)
            }
            .frame(width: 7)
            Text(entry.text)
                .font(.system(size: 12, weight: entry.kind == .prompt ? .semibold : .regular,
                              design: entry.kind == .tool ? .monospaced : .default))
                .foregroundStyle(textColor)
                .padding(.bottom, 10)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
    private var dotColor: Color {
        switch entry.kind { case .prompt: Theme.text; case .tool: Theme.mint; case .waiting: Theme.champagne; case .done: Theme.secondary }
    }
    private var textColor: Color {
        switch entry.kind { case .waiting: Theme.champagne; case .prompt: Theme.text; default: Theme.text.opacity(0.8) }
    }
}

// MARK: - 接入

private struct ConnectView: View {
    @State private var connected = Set(AgentKind.connected)
    @State private var pending: (agent: AgentKind, install: Bool)?
    @State private var busy = false
    @State private var message: String?
    @State private var mcpConnected = Set(AgentKind.allCases.filter(MCPInstaller.isConnected))
    @State private var mcpPending: (agent: AgentKind, install: Bool)?
    @State private var copied = false
    @State private var customs = CustomAgents.all
    @State private var customRemove: CustomAgent?
    @State private var showAddCustom = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(title: L("接入 Agent"), subtitle: L("每个 agent 单独授权，可以随时断开。所有会话数据只在本机处理。"))

                VStack(spacing: 0) {
                    ForEach(Array(AgentKind.allCases.enumerated()), id: \.element) { i, agent in
                        if i > 0 { Divider().overlay(Color.white.opacity(0.05)) }
                        let on = connected.contains(agent)
                        AgentRow(name: agent.displayName, detail: detail(agent, on), connected: on) {
                            if on || agent.isInstalled {
                                Button(on ? L("断开") : L("接入")) { pending = (agent, !on) }
                                    .buttonStyle(PillButtonStyle(primary: !on))
                                    .disabled(busy)
                            } else {
                                SoonBadge(text: L("未安装"))
                            }
                        }
                    }
                    Divider().overlay(Color.white.opacity(0.05))
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))

                // 通用接入：MCP 汇报工具
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("通用接入 · 进度汇报")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(L("给 agent 装一个 AgentDock 工具，它做事时会顺手汇报「在做什么、第几步 / 共几步」。没有 hook 的 agent 也能用；和上面的 hook 一起用，进度会更准。"))
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 8)

                VStack(spacing: 0) {
                    ForEach(Array(AgentKind.allCases.enumerated()), id: \.element) { i, agent in
                        if i > 0 { Divider().overlay(Color.white.opacity(0.05)) }
                        let on = mcpConnected.contains(agent)
                        AgentRow(name: agent.displayName,
                                 detail: on ? L("已装进度汇报工具") : (agent.isInstalled ? L("可以装进度汇报工具") : L("本机没有检测到 {0}", agent.displayName)),
                                 connected: on) {
                            if on || agent.isInstalled {
                                Button(on ? L("移除") : L("安装")) { mcpPending = (agent, !on) }
                                    .buttonStyle(PillButtonStyle(primary: !on))
                                    .disabled(busy)
                            } else {
                                SoonBadge(text: L("未安装"))
                            }
                        }
                    }
                    Divider().overlay(Color.white.opacity(0.05))
                    AgentRow(name: L("其他 agent"), detail: L("Cursor、VS Code 等支持 MCP 的 agent：把配置粘贴进它的 MCP 设置"), connected: false) {
                        Button(copied ? L("已复制") : L("复制配置")) {
                            try? MCPInstaller.installLauncher()
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(MCPInstaller.genericSnippet, forType: .string)
                            copied = true
                        }
                        .buttonStyle(PillButtonStyle(primary: false))
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))

                // 自定义 agent：自己的 agent / harness
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("自定义 agent")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(L("你自己的 agent 或 harness：支持 Claude Code 格式的 hook，或者支持 MCP，就能接进来。也可以用一行命令接入，适合写进它的安装脚本。"))
                            .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button(L("添加")) { showAddCustom = true }.buttonStyle(PillButtonStyle(primary: false)).disabled(busy)
                }
                .padding(.top, 8)

                if !customs.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(customs.enumerated()), id: \.element.id) { i, agent in
                            if i > 0 { Divider().overlay(Color.white.opacity(0.05)) }
                            let on = CustomAgents.hooksConnected(agent) || CustomAgents.mcpConnected(agent)
                            AgentRow(name: agent.name, detail: on ? L("已接入 · {0}", agent.detail) : L("配置文件里的条目不见了，可以断开后重新添加"), connected: on) {
                                HStack(spacing: 8) {
                                    Button(L("复制命令")) {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(agent.oneLiner, forType: .string)
                                        message = L("已复制 {0} 的一行接入命令。", agent.name)
                                    }
                                    .buttonStyle(PillButtonStyle(primary: false))
                                    Button(L("断开")) { customRemove = agent }
                                        .buttonStyle(PillButtonStyle(primary: false)).disabled(busy)
                                }
                            }
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
                }

                if let message {
                    Text(message).font(.system(size: 12)).foregroundStyle(Theme.secondary).textSelection(.enabled)
                }
            }
            .padding(.horizontal, 28).padding(.top, 40).padding(.bottom, 28)
        }
        .alert(pending.map { $0.install ? L("接入 {0} 将会：", $0.agent.displayName) : L("断开 {0}？", $0.agent.displayName) } ?? "",
               isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button(L("取消"), role: .cancel) { pending = nil }
            Button(pending?.install == true ? L("允许并接入") : L("断开")) {
                if let p = pending { apply(p.agent, install: p.install) }
            }
        } message: {
            Text(pending.map { $0.install ? $0.agent.changeSummary : L("会先备份配置文件，然后只移除 AgentDock 添加的 hook。") } ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: .agentDockConnectionsChanged)) { _ in
            customs = CustomAgents.all
        }
        .sheet(isPresented: $showAddCustom) {
            AddCustomAgentSheet { agent in
                showAddCustom = false
                guard let agent else { return }
                do {
                    let backups = try CustomAgents.connect(agent)
                    message = L("已接入 {0}。新开的会话会出现在主页。", agent.name)
                        + (backups.isEmpty ? "" : L("\n原配置已备份到：") + backups.map(\.path).joined(separator: L("、")))
                } catch {
                    message = L("操作失败：{0}", error.localizedDescription)
                }
                customs = CustomAgents.all
                NotificationCenter.default.post(name: .agentDockConnectionsChanged, object: nil)
            }
        }
        .alert(customRemove.map { L("断开 {0}？", $0.name) } ?? "",
               isPresented: Binding(get: { customRemove != nil }, set: { if !$0 { customRemove = nil } })) {
            Button(L("取消"), role: .cancel) { customRemove = nil }
            Button(L("断开")) {
                guard let agent = customRemove else { return }
                customRemove = nil
                do {
                    let backups = try CustomAgents.disconnect(agent)
                    message = L("已断开 {0}。", agent.name) + (backups.isEmpty ? "" : L("\n原配置已备份到：") + backups.map(\.path).joined(separator: L("、")))
                } catch {
                    message = L("操作失败：{0}", error.localizedDescription)
                }
                customs = CustomAgents.all
                NotificationCenter.default.post(name: .agentDockConnectionsChanged, object: nil)
            }
        } message: {
            Text(L("会先备份配置文件，然后只移除 AgentDock 添加的条目。"))
        }
        .alert(mcpPending.map { $0.install ? L("给 {0} 安装进度汇报工具：", $0.agent.displayName) : L("移除 {0} 的进度汇报工具？", $0.agent.displayName) } ?? "",
               isPresented: Binding(get: { mcpPending != nil }, set: { if !$0 { mcpPending = nil } })) {
            Button(L("取消"), role: .cancel) { mcpPending = nil }
            Button(mcpPending?.install == true ? L("允许并安装") : L("移除")) {
                if let p = mcpPending { applyMCP(p.agent, install: p.install) }
            }
        } message: {
            Text(mcpPending.map { $0.install ? MCPInstaller.summary($0.agent) : L("会先备份配置文件，然后只移除名为 agentdock 的工具。") } ?? "")
        }
    }

    private func applyMCP(_ agent: AgentKind, install: Bool) {
        mcpPending = nil
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result: String
            do {
                let backup = install ? try MCPInstaller.connect(agent) : try MCPInstaller.disconnect(agent)
                result = (install ? L("已给 {0} 装上进度汇报工具，新开的会话生效。", agent.displayName) : L("已移除 {0} 的进度汇报工具。", agent.displayName))
                    + (backup.map { L("\n原配置已备份到：{0}", $0.path) } ?? "")
            } catch {
                result = L("操作失败：{0}", error.localizedDescription)
            }
            DispatchQueue.main.async {
                mcpConnected = Set(AgentKind.allCases.filter(MCPInstaller.isConnected))
                message = result
                busy = false
            }
        }
    }

    private func detail(_ agent: AgentKind, _ on: Bool) -> String {
        if on { return L("已接入 · {0} 个事件", agent.events.count) }
        if !agent.isInstalled { return L("本机没有检测到 {0}", agent.displayName) }
        return L("已检测到，尚未接入")
    }

    private func apply(_ agent: AgentKind, install: Bool) {
        pending = nil
        busy = true
        message = install ? L("正在接入 {0}…", agent.displayName) : nil
        // Codex 需要启动一次 codex 进程来登记信任，放到后台做
        DispatchQueue.global(qos: .userInitiated).async {
            let result: String
            do {
                if install {
                    let (backup, note) = try agent.connect()
                    result = L("已接入 {0}。新开的会话会出现在主页。", agent.displayName)
                        + (backup.map { L("\n原配置已备份到：{0}", $0.path) } ?? "")
                        + (note.map { L("\n注意：{0}", $0) } ?? "")
                } else {
                    let backup = try agent.disconnect()
                    result = L("已断开 {0}。", agent.displayName) + (backup.map { L("\n原配置已备份到：{0}", $0.path) } ?? "")
                }
            } catch {
                result = L("操作失败：{0}", error.localizedDescription)
            }
            DispatchQueue.main.async {
                connected = Set(AgentKind.connected)
                message = result
                busy = false
                NotificationCenter.default.post(name: .agentDockConnectionsChanged, object: nil)
            }
        }
    }
}

/// 手动添加自定义 agent：填好后先显示要改的内容，再接入
private struct AddCustomAgentSheet: View {
    let done: (CustomAgent?) -> Void
    @State private var name = ""
    @State private var hooks = ""
    @State private var mcp = ""
    @State private var rules = ""
    @State private var error: String?
    @State private var preview: CustomAgent?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(preview == nil ? L("添加自定义 agent") : L("接入「{0}」将会：", preview!.name)).font(.system(size: 15, weight: .semibold))
            if let preview {
                Text(preview.summary).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("同样效果的一行命令：")).font(.system(size: 11)).foregroundStyle(.secondary)
                    Text(preview.oneLiner).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                field(L("名字"), L("比如 My Agent"), $name)
                field(L("hook 配置文件"), L("可选，Claude Code 格式的 JSON，比如 ~/.myagent/settings.json"), $hooks)
                field(L("MCP 配置文件"), L("可选，.json（mcpServers）或 .toml，比如 ~/.myagent/mcp.json"), $mcp)
                field(L("规则文件"), L("可选，Markdown，比如 ~/.myagent/AGENTS.md"), $rules)
                Text(L("hook 和 MCP 至少填一个。文件不存在会新建。")).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button(L("取消")) { done(nil) }.keyboardShortcut(.cancelAction)
                if let preview {
                    Button(L("允许并接入")) { done(preview) }.keyboardShortcut(.defaultAction)
                } else {
                    Button(L("下一步")) {
                        do {
                            preview = try CustomAgents.make(name: name, id: nil, hooks: hooks, mcp: mcp, rules: rules, app: nil)
                            error = nil
                        } catch let e { error = e.localizedDescription }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(width: 520)
    }

    private func field(_ title: String, _ hint: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12, weight: .medium))
            TextField(hint, text: text).textFieldStyle(.roundedBorder)
        }
    }
}

extension Notification.Name {
    static let agentDockConnectionsChanged = Notification.Name("agentDockConnectionsChanged")
}

private struct AgentRow<Trailing: View>: View {
    let name: String
    let detail: String
    let connected: Bool
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            AgentLogo(agentName: name, size: 32, dimmed: !connected)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                Text(detail).font(.system(size: 12)).foregroundStyle(connected ? Theme.mint : Theme.secondary)
            }
            Spacer()
            trailing()
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

private struct SoonBadge: View {
    var text = L("即将支持")
    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().strokeBorder(Color.white.opacity(0.12)))
    }
}

struct PillButtonStyle: ButtonStyle {
    var primary = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(primary ? Color(white: 0.07) : Theme.text)
            .padding(.horizontal, 14).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7).fill(primary ? Theme.primaryButton : Color.white.opacity(0.1)))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct SettingsGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content() }
            .font(.system(size: 13))
            .foregroundStyle(Theme.text)
            .padding(16)
            .frame(maxWidth: 880, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
    }
}
