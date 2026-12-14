import AppKit
import SwiftUI

/// 首次使用引导：欢迎（选语言）→ 接入 agent → 提醒方式 → 完成。
/// 设置页「关于」里可以重新打开。步骤放在 model 里，切换语言重建界面时不会回到第一步。
@MainActor
final class OnboardingController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model = OnboardingModel()
    /// 走完或关掉引导之后（打开主窗口 / 浮窗）
    var onFinish: (() -> Void)?

    static var needed: Bool { !UserDefaults.standard.bool(forKey: Prefs.onboarded) }

    func show() {
        // 调试：AGENTDOCK_DEBUG_ONBOARD_STEP=2 直接停在第 3 步，方便截图
        model.step = Int(ProcessInfo.processInfo.environment["AGENTDOCK_DEBUG_ONBOARD_STEP"] ?? "") ?? 0
        model.results = []
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 560),
                                  styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.backgroundColor = NSColor(red: 0.051, green: 0.051, blue: 0.059, alpha: 1)
            window.appearance = NSAppearance(named: .darkAqua)
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: OnboardingRoot(model: model) { [weak self] in self?.finish() })
            window.center()
            window.delegate = self
            self.window = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func finish() {
        window?.close()   // windowWillClose 里收尾
    }

    func windowWillClose(_ notification: Notification) {
        UserDefaults.standard.set(true, forKey: Prefs.onboarded)
        NSApp.setActivationPolicy(.accessory)
        onFinish?()
    }
}

@MainActor
final class OnboardingModel: ObservableObject {
    @Published var step = 0
    /// 勾选要接入的 agent（默认：本机装了、还没接入的都勾上）
    @Published var selected: Set<AgentKind> = Set(AgentKind.allCases.filter { $0.isInstalled && !$0.isConnected })
    @Published var withProgress = true
    @Published var busy = false
    /// 接入结果，一行一个 agent
    @Published var results: [String] = []

    func connectSelected() {
        let agents = AgentKind.allCases.filter { selected.contains($0) }
        guard !agents.isEmpty else { step += 1; return }
        busy = true
        let progress = withProgress
        // Codex 要启动一次 codex 登记信任，放后台做
        DispatchQueue.global(qos: .userInitiated).async {
            var lines: [String] = []
            for agent in agents {
                do {
                    let (_, note) = try agent.connect()
                    if progress { _ = try? MCPInstaller.connect(agent) }
                    lines.append("✓ " + agent.displayName + (note.map { " — " + $0 } ?? ""))
                } catch {
                    lines.append("✗ " + L("{0}：{1}", agent.displayName, error.localizedDescription))
                }
            }
            DispatchQueue.main.async {
                self.results = lines
                self.busy = false
                self.selected = []
                NotificationCenter.default.post(name: .agentDockConnectionsChanged, object: nil)
                self.step += 1
            }
        }
    }
}

/// 换语言时整个界面按新语言重建（状态在 model 里，不会丢）
private struct OnboardingRoot: View {
    @ObservedObject var model: OnboardingModel
    let onDone: () -> Void
    @AppStorage(AppLanguage.prefKey) private var language = AppLanguage.system.rawValue

    var body: some View {
        OnboardingView(model: model, onDone: onDone)
            .id(language)
            .frame(width: 600, height: 560)
            .environment(\.colorScheme, .dark)
            .focusEffectDisabled()
    }
}

private struct OnboardingView: View {
    @ObservedObject var model: OnboardingModel
    let onDone: () -> Void
    @AppStorage(AppLanguage.prefKey) private var language = AppLanguage.system.rawValue
    @AppStorage(Prefs.alertStyle) private var alertStyle = AlertStyle.popup.rawValue
    @AppStorage(Prefs.showFloatingOnLaunch) private var showFloating = true
    @AppStorage(Sounds.prefKey) private var alertSound = AlertSound.crisp.rawValue

    private let steps = 4

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.step {
                case 0: welcome
                case 1: connect
                case 2: alerts
                default: done
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 44).padding(.top, 52)
            .transition(.opacity)
            .id(model.step)

            footer
        }
        .foregroundStyle(Theme.text)
        .animation(.easeOut(duration: 0.2), value: model.step)
    }

    // MARK: 第 1 步：欢迎

    private var welcome: some View {
        VStack(spacing: 18) {
            DockMark(width: 72)
                .padding(.top, 18)
            Text(L("欢迎使用 AgentDock")).font(.system(size: 26, weight: .bold))
            Text(L("把本机所有 AI 编程 agent 的状态放在菜单栏：谁在工作、做到哪了、谁在等你批准。"))
                .font(.system(size: 14)).foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 420)
            VStack(alignment: .leading, spacing: 10) {
                bullet("circle.fill", Theme.champagne, L("需要你时：菜单栏图标跳动、弹窗、响一声，部分 agent 可以直接批准"))
                bullet("circle.fill", Theme.mint, L("工作中：白色，底部细线随进度前进"))
                bullet("lock.fill", Theme.secondary, L("只在本机运行，不联网、不上传任何数据"))
            }
            .padding(.top, 6)
            HStack(spacing: 10) {
                Text(L("语言")).font(.system(size: 13)).foregroundStyle(Theme.secondary)
                Picker("", selection: $language) {
                    ForEach(AppLanguage.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 330)
            }
            .padding(.top, 14)
        }
    }

    private func bullet(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 8)).foregroundStyle(color).frame(width: 12)
            Text(text).font(.system(size: 13)).foregroundStyle(Color(white: 0.85))
        }
    }

    // MARK: 第 2 步：接入 agent

    private var installed: [AgentKind] { AgentKind.allCases.filter(\.isInstalled) }

    private var connect: some View {
        VStack(alignment: .leading, spacing: 14) {
            title(L("接入你的 agent"), L("勾选要接入的 agent。接入前会备份它们的配置文件，只添加 AgentDock 自己的条目，随时可以在「接入 Agent」页断开。"))
            if installed.isEmpty {
                Text(L("这台 Mac 上还没检测到支持的 agent。装好之后可以在「接入 Agent」页接入，也可以接入你自己的 agent。"))
                    .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(installed) { agent in
                            agentRow(agent)
                            if agent != installed.last { Divider().opacity(0.3).padding(.leading, 58) }
                        }
                    }
                }
                .frame(maxHeight: 250)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.06)))
                Toggle(isOn: $model.withProgress) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("同时装进度汇报工具")).font(.system(size: 13))
                        Text(L("让 agent 主动报告「第几步 / 共几步」，进度更准")).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    }
                }
                .toggleStyle(.switch)
            }
        }
    }

    private func agentRow(_ agent: AgentKind) -> some View {
        let on = agent.isConnected
        let checked = model.selected.contains(agent)
        return HStack(spacing: 12) {
            AgentLogo(agentName: agent.displayName, size: 30, dimmed: !(on || checked))
            Text(agent.displayName).font(.system(size: 13, weight: .semibold))
            Spacer()
            if on {
                Text(L("已接入")).font(.system(size: 12)).foregroundStyle(Theme.mint)
            } else {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18)).foregroundStyle(checked ? Theme.mint : Theme.tertiary)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !on else { return }
            if checked { model.selected.remove(agent) } else { model.selected.insert(agent) }
        }
    }

    // MARK: 第 3 步：提醒

    private var alerts: some View {
        VStack(alignment: .leading, spacing: 14) {
            title(L("怎么提醒你"), L("agent 需要你批准或干完活时，用哪种方式告诉你。之后可以在设置里改。"))
            VStack(spacing: 8) {
                ForEach(AlertStyle.allCases) { style in
                    choice(style.label, styleDetail(style), selected: alertStyle == style.rawValue) { alertStyle = style.rawValue }
                }
            }
            HStack {
                Text(L("提示音")).font(.system(size: 13))
                Spacer()
                Picker("", selection: $alertSound) {
                    ForEach(AlertSound.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                .onChange(of: alertSound) { _, v in if v != AlertSound.off.rawValue { Sounds.play(.approval, force: true) } }
            }
            Toggle(isOn: $showFloating) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("显示置顶浮窗")).font(.system(size: 13))
                    Text(L("屏幕右上角的小窗口，始终在最前，可拖动、可缩成竖条")).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
            }
            .toggleStyle(.switch)
        }
    }

    private func styleDetail(_ style: AlertStyle) -> String {
        switch style {
        case .popup: L("从屏幕右上角弹出卡片，可以直接批准 / 拒绝")
        case .system: L("用 macOS 通知中心；批准要回终端或打开菜单栏面板")
        case .none: L("只在菜单栏图标和浮窗里提示，不弹出任何东西")
        }
    }

    private func choice(_ title: String, _ detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 16)).foregroundStyle(selected ? Theme.champagne : Theme.tertiary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(detail).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Theme.champagne.opacity(0.08) : Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Theme.champagne.opacity(0.4) : Color.white.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 第 4 步：完成

    private var done: some View {
        VStack(alignment: .leading, spacing: 14) {
            title(L("准备好了"), L("AgentDock 会一直待在菜单栏里。几个小提示："))
            if !model.results.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.results, id: \.self) { Text($0).font(.system(size: 12)).foregroundStyle(Color(white: 0.85)) }
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            }
            VStack(alignment: .leading, spacing: 10) {
                bullet("1.circle", Theme.secondary, L("接入后要新开一个会话，它才会出现在 AgentDock 里"))
                bullet("2.circle", Theme.secondary, L("点任何一张卡片，都会跳回那个会话所在的终端"))
                bullet("3.circle", Theme.secondary, L("刘海屏 Mac 菜单栏太挤时，图标可能被藏起来，可以用置顶浮窗代替"))
                bullet("4.circle", Theme.secondary, L("想接入你自己的 agent，去「接入 Agent → 自定义 agent」"))
            }
        }
    }

    private func title(_ text: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text).font(.system(size: 22, weight: .bold))
            Text(detail).font(.system(size: 13)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 底栏：进度点 + 按钮

    private var footer: some View {
        HStack {
            HStack(spacing: 6) {
                ForEach(0..<steps, id: \.self) { i in
                    Capsule().fill(i == model.step ? Theme.champagne : Color.white.opacity(0.15))
                        .frame(width: i == model.step ? 18 : 6, height: 6)
                }
            }
            Spacer()
            if model.step > 0 && model.step < steps - 1 {
                Button(L("上一步")) { model.step -= 1 }.buttonStyle(PillButtonStyle(primary: false))
            }
            switch model.step {
            case 0:
                Button(L("开始")) { model.step = 1 }.buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
            case 1:
                if model.busy {
                    ProgressView().controlSize(.small).padding(.horizontal, 8)
                } else if model.selected.isEmpty {
                    Button(L("下一步")) { model.step = 2 }.buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
                } else {
                    Button(L("跳过")) { model.step = 2 }.buttonStyle(PillButtonStyle(primary: false))
                    Button(L("接入所选（{0}）", model.selected.count)) { model.connectSelected() }
                        .buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
                }
            case 2:
                Button(L("下一步")) { model.step = 3 }.buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
            default:
                Button(L("开始使用")) { onDone() }.buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 20)
        .background(Color.white.opacity(0.02))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
    }
}
