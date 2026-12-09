import AppKit
import ServiceManagement
import SwiftUI

enum Prefs {
    static let showFloatingOnLaunch = "showFloatingOnLaunch"
    static let openMainWindowOnLaunch = "openMainWindowOnLaunch"
    /// 提醒方式：popup = AgentDock 弹窗，system = 系统通知，none = 不弹（见 AlertStyle）
    static let alertStyle = "alertStyle"
    /// agent 干完活时也提醒
    static let alertOnDone = "alertOnDone"
    /// 在 AgentDock 里等你批准多少秒（10 / 20 / 30）
    static let decisionWait = "decisionWait"
    /// 看过首次使用引导
    static let onboarded = "onboarded"

    static func register() {
        UserDefaults.standard.register(defaults: [
            showFloatingOnLaunch: true, openMainWindowOnLaunch: true,
            alertStyle: AlertStyle.popup.rawValue, alertOnDone: true, decisionWait: 30, onboarded: false,
        ])
    }
}

enum AlertStyle: String, CaseIterable, Identifiable {
    case popup, system, none
    var id: String { rawValue }
    var label: String {
        switch self {
        case .popup: L("AgentDock 弹窗")
        case .system: L("系统通知")
        case .none: L("不弹出")
        }
    }
}

/// 设置页：通用 / 浮窗 / 提醒与声音 / 隐私与数据 / 关于
struct SettingsView: View {
    @ObservedObject var store: SessionStore
    let floating: FloatingPanelController
    @AppStorage(AppLanguage.prefKey) private var language = AppLanguage.system.rawValue
    @AppStorage(Prefs.showFloatingOnLaunch) private var showFloating = true
    @AppStorage(Prefs.openMainWindowOnLaunch) private var openMain = true
    @AppStorage("floatingExpandStyle") private var expandStyle = "side"
    @AppStorage(Prefs.alertStyle) private var alertStyle = AlertStyle.popup.rawValue
    @AppStorage(Prefs.alertOnDone) private var alertOnDone = true
    @AppStorage(Prefs.decisionWait) private var decisionWait = 30
    @AppStorage(Sounds.prefKey) private var alertSound = AlertSound.crisp.rawValue
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var cleared = false

    static let repoURL = URL(string: "https://github.com/A1ice17/AgentDock")!
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                PageHeader(title: L("设置"), subtitle: L("所有数据只在这台 Mac 上处理，不联网"))

                section(L("通用"))
                SettingsGroup {
                    SettingRow(L("语言"), L("界面文字使用的语言")) {
                        Picker("", selection: $language) {
                            ForEach(AppLanguage.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                        .pickerStyle(.menu).labelsHidden().frame(width: 190)
                    }
                    Divider().opacity(0.4)
                    SettingToggle(L("开机自动启动"), isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                    if let loginError {
                        Text(loginError).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    }
                    SettingToggle(L("启动时打开主窗口"), isOn: $openMain)
                }

                section(L("置顶浮窗"))
                SettingsGroup {
                    SettingRow(L("置顶浮窗"), L("可拖动、始终在最前；也可以在菜单栏面板里点图钉打开")) {
                        Button(L("显示 / 隐藏")) { floating.toggle() }.buttonStyle(PillButtonStyle(primary: false))
                    }
                    SettingToggle(L("启动时显示置顶浮窗"), isOn: $showFloating)
                    Divider().opacity(0.4)
                    SettingRow(L("浮窗里查看会话"), L("鼠标放在 agent 上时，它的会话怎么显示")) {
                        Picker("", selection: $expandStyle) {
                            Text(L("侧边弹出")).tag("side")
                            Text(L("原地展开")).tag("inline")
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 180)
                    }
                }

                section(L("提醒与声音"))
                SettingsGroup {
                    SettingRow(L("提醒方式"), alertStyleDetail) {
                        Picker("", selection: $alertStyle) {
                            ForEach(AlertStyle.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                        .pickerStyle(.menu).labelsHidden().frame(width: 190)
                    }
                    if alertStyle == AlertStyle.system.rawValue {
                        HStack {
                            Text(L("系统通知要在系统设置里允许 AgentDock")).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                            Spacer()
                            Button(L("打开通知设置")) {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .buttonStyle(PillButtonStyle(primary: false))
                        }
                    }
                    SettingToggle(L("agent 完成时也提醒"), isOn: $alertOnDone)
                    Divider().opacity(0.4)
                    SettingRow(L("批准等待时长"), L("在 AgentDock 里等你批准多久，超时就交回终端，由 agent 在终端里问你")) {
                        Picker("", selection: $decisionWait) {
                            ForEach([10, 20, 30], id: \.self) { Text(L("{0} 秒", $0)).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 180)
                    }
                    Divider().opacity(0.4)
                    SettingRow(L("提示音"), L("agent 需要你、或者干完活时响一下")) {
                        Picker("", selection: $alertSound) {
                            ForEach(AlertSound.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 180)
                    }
                    if alertSound != AlertSound.off.rawValue {
                        HStack(spacing: 8) {
                            Text(L("试听")).foregroundStyle(Theme.secondary)
                            Spacer()
                            Button(L("请你批准")) { Sounds.play(.approval, force: true) }.buttonStyle(PillButtonStyle(primary: false))
                            Button(L("需要你")) { Sounds.play(.waiting, force: true) }.buttonStyle(PillButtonStyle(primary: false))
                            Button(L("完成")) { Sounds.play(.done, force: true) }.buttonStyle(PillButtonStyle(primary: false))
                        }
                    }
                }

                section(L("隐私与数据"))
                SettingsGroup {
                    Text(L("AgentDock 只监听本机 127.0.0.1:47321，会话数据只保存在内存里，退出即清空，不上传到任何地方。"))
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    SettingRow(L("清空记录"), L("移除已完成和空闲的会话，以及最近动态")) {
                        Button(cleared ? L("已清空") : L("清空")) {
                            store.clearHistory()
                            cleared = true
                        }
                        .buttonStyle(PillButtonStyle(primary: false)).disabled(cleared)
                    }
                    SettingRow(L("AgentDock 的文件"), L("hook 转发脚本、MCP 启动脚本、自定义 agent 登记，都在 ~/.agentdock")) {
                        Button(L("在访达中显示")) {
                            let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agentdock")
                            NSWorkspace.shared.activateFileViewerSelecting([dir])
                        }
                        .buttonStyle(PillButtonStyle(primary: false))
                    }
                }

                section(L("关于"))
                SettingsGroup {
                    HStack(spacing: 12) {
                        DockMark(width: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("AgentDock").font(.system(size: 14, weight: .semibold))
                            Text(L("版本 {0} · MIT 开源许可", version)).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Button("GitHub") { NSWorkspace.shared.open(Self.repoURL) }.buttonStyle(PillButtonStyle(primary: false))
                        Button(L("欢迎引导")) { AppActions.showOnboarding() }.buttonStyle(PillButtonStyle(primary: false))
                    }
                }
            }
            .padding(.horizontal, 28).padding(.top, 40).padding(.bottom, 28)
        }
        .toggleStyle(.switch)
    }

    private var alertStyleDetail: String {
        switch AlertStyle(rawValue: alertStyle) ?? .popup {
        case .popup: L("从屏幕右上角弹出卡片，可以直接批准 / 拒绝")
        case .system: L("用 macOS 通知中心；批准要回终端或打开菜单栏面板")
        case .none: L("只在菜单栏图标和浮窗里提示，不弹出任何东西")
        }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
            .padding(.top, 14).padding(.leading, 2)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = L("设置失败：{0}（可以把 app 拖进「应用程序」文件夹后再试）", error.localizedDescription)
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

/// 设置里的一行：左边标题 + 说明，右边控件
struct SettingRow<Trailing: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let trailing: () -> Trailing

    init(_ title: String, _ detail: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title; self.detail = detail; self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing()
        }
    }
}

/// 开关行：文字在左、开关靠右对齐
struct SettingToggle: View {
    let title: String
    @Binding var isOn: Bool
    init(_ title: String, isOn: Binding<Bool>) { self.title = title; self._isOn = isOn }
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch)
        }
    }
}
