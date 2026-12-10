import AppKit
import SwiftUI
import UserNotifications

@main
struct AgentDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // MCP 模式：被 agent 当作 MCP 工具启动，走 stdio，不启动界面
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--mcp") {
            MCPServer.run(agentArg: args.count > i + 1 && !args[i + 1].hasPrefix("-") ? args[i + 1] : nil)
        }
    }

    var body: some Scene {
        // 菜单栏图标由 StatusItemController 手动创建（方便控制位置），这里只需要一个占位 Scene
        Settings { EmptyView() }
    }
}

private func runCLI(_ cmd: String, agent: AgentKind?) {
    if cmd == "--status" || agent == nil {
        for a in AgentKind.allCases {
            print("\(a.rawValue)\tinstalled=\(a.isInstalled)\thooks=\(a.isConnected)\tmcp=\(MCPInstaller.isConnected(a))\t\(a.configURL.path)")
        }
        for c in CustomAgents.all {
            print("\(c.id)\tcustom=\(c.name)\thooks=\(CustomAgents.hooksConnected(c))\tmcp=\(CustomAgents.mcpConnected(c))\t\(c.hooks ?? c.mcp ?? "-")")
        }
        return
    }
    guard let agent else { return }
    do {
        if cmd == "--connect" {
            let (backup, note) = try agent.connect()
            print("connected \(agent.rawValue); backup=\(backup?.path ?? "-")" + (note.map { "; note=\($0)" } ?? ""))
        } else {
            let backup = try agent.disconnect()
            print("disconnected \(agent.rawValue); backup=\(backup?.path ?? "-")")
        }
    } catch {
        print("error: \(error.localizedDescription)")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let store = SessionStore()
    private var server: EventServer?
    lazy var floating = FloatingPanelController(store: store)
    private var statusItem: StatusItemController?
    private var popup: PopupController?
    lazy var mainWindow = MainWindowController(store: store, floating: floating)
    lazy var onboarding = OnboardingController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 命令行用法：AgentDock --connect codex / --disconnect kimi / --status（方便脚本化，执行完即退出）
        let args = CommandLine.arguments
        if let i = args.firstIndex(where: { ["--connect-mcp", "--disconnect-mcp"].contains($0) }) {
            let agent = args.count > i + 1 ? AgentKind(rawValue: args[i + 1]) : nil
            if let agent {
                do {
                    let backup = args[i] == "--connect-mcp" ? try MCPInstaller.connect(agent) : try MCPInstaller.disconnect(agent)
                    print("\(args[i]) \(agent.rawValue) ok; backup=\(backup?.path ?? "-")")
                } catch { print("error: \(error.localizedDescription)") }
            }
            exit(0)
        }
        // 命令行登记自定义 agent：AgentDock --connect-custom "agentdock://connect?..." / --disconnect-custom <id>
        if let i = args.firstIndex(where: { ["--connect-custom", "--disconnect-custom"].contains($0) }), args.count > i + 1 {
            do {
                if args[i] == "--connect-custom" {
                    guard let url = CustomAgents.url(from: args[i + 1]) else { throw NSError(domain: "AgentDock", code: 6, userInfo: [NSLocalizedDescriptionKey: L("链接格式不对")]) }
                    let agent = try CustomAgents.parse(url)
                    let backups = try CustomAgents.connect(agent)
                    print("connected custom \(agent.id) (\(agent.name)); backups=\(backups.map(\.path))")
                } else if let agent = CustomAgents.agent(id: args[i + 1]) {
                    let backups = try CustomAgents.disconnect(agent)
                    print("disconnected custom \(agent.id); backups=\(backups.map(\.path))")
                } else {
                    print("error: 没有登记过 \(args[i + 1])")
                }
            } catch { print("error: \(error.localizedDescription)") }
            exit(0)
        }
        if let i = args.firstIndex(where: { ["--connect", "--disconnect", "--status"].contains($0) }) {
            runCLI(args[i], agent: args.count > i + 1 ? AgentKind(rawValue: args[i + 1]) : nil)
            exit(0)
        }
        NSApp.setActivationPolicy(.accessory)
        Prefs.register()
        HookInstaller.refreshScriptIfInstalled()
        MCPInstaller.refreshLauncherIfInstalled()
        OpenCodePlugin.refreshIfInstalled()

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        let store = self.store
        let server = EventServer(onEvent: { json, headers in
            Task { @MainActor in store.ingest(json, headers: headers) }
        }, onDecide: { json, headers, token, reply in
            Task { @MainActor in store.requestDecision(json, headers: headers, token: token, reply: reply) }
        }, onDecideGone: { token in
            Task { @MainActor in store.decisionHandledElsewhere(token) }
        })
        do {
            try server.start()
        } catch {
            NSLog("AgentDock: failed to start server: \(error)")
        }
        self.server = server
        let statusItem = StatusItemController(store: store)
        self.statusItem = statusItem
        floating.onOpenMain = { [weak self] in self?.mainWindow.show() }
        let popup = PopupController(store: store)
        popup.isPanelOpen = { statusItem.isPopoverShown }
        self.popup = popup
        AppActions.openMain = { [weak self] page in statusItem.closePopover(); self?.mainWindow.show(page: page) }
        AppActions.toggleFloating = { [weak self] in statusItem.closePopover(); self?.floating.toggle() }
        AppActions.showPanel = { statusItem.showPopover() }
        // 调试：AGENTDOCK_DEBUG_PANEL=1 启动后自动打开菜单栏面板，方便截图
        if ProcessInfo.processInfo.environment["AGENTDOCK_DEBUG_PANEL"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { statusItem.showPopover(takeFocus: false) }
        }
        AppActions.showOnboarding = { [weak self] in statusItem.closePopover(); self?.onboarding.show() }
        upgradeOldHooks()
        let defaults = UserDefaults.standard
        // 第一次用：先走引导，走完再按选好的设置打开浮窗 / 主窗口
        if OnboardingController.needed {
            onboarding.onFinish = { [weak self] in
                guard let self else { return }
                self.onboarding.onFinish = nil
                if defaults.bool(forKey: Prefs.showFloatingOnLaunch) { self.floating.show() }
                self.mainWindow.show()
            }
            onboarding.show()
        } else {
            if defaults.bool(forKey: Prefs.showFloatingOnLaunch) { floating.show() }
            if defaults.bool(forKey: Prefs.openMainWindowOnLaunch) { mainWindow.show() }
        }
    }

    /// 旧版本接入的 Claude Code / Codex：升级成能在 AgentDock 里批准的新配置（只改 AgentDock 自己的条目，先备份）
    private func upgradeOldHooks() {
        let targets = [AgentKind.claude, .codex, .antigravity].filter(\.needsUpgrade)
        guard !targets.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async {
            for agent in targets {
                do { _ = try agent.connect() } catch { NSLog("AgentDock: upgrade \(agent.rawValue) failed: \(error)") }
            }
            DispatchQueue.main.async { NotificationCenter.default.post(name: .agentDockConnectionsChanged, object: nil) }
        }
    }

    // agentdock://connect?... ：登记自定义 agent（弹确认框）
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { CustomAgents.handle(url) }
    }

    // 再次打开 app（启动台 / 访达 / 程序坞）时打开主窗口
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        mainWindow.show()
        return false
    }

    // 关掉主窗口不退出，继续在菜单栏运行
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // 应用在前台时也显示横幅
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    // 点通知跳回对应终端
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let terminal = response.notification.request.content.userInfo["terminal"] as? String
        Task { @MainActor in TerminalLauncher.activate(terminal) }
        completionHandler()
    }
}
