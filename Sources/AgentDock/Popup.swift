import AppKit
import Combine
import SwiftUI

/// 面板收起时的独立弹窗（设计稿 ⑤）
/// - 需要你：从菜单栏下方弹下一张卡片，停留 30 秒（底部细线倒计时），时间到收回，菜单栏 logo 继续跳
/// - 同时有多条：叠成一摞，只展开最急的那条
/// - 完成：一条小横幅，4 秒后自动消失
@MainActor
final class PopupModel: ObservableObject {
    @Published var waitingIDs: [String] = []
    @Published var shownAt = Date()
    @Published var bannerID: String?
}

@MainActor
final class PopupController {
    private let store: SessionStore
    private let model = PopupModel()
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?
    private var bannerWork: DispatchWorkItem?
    private var cancellable: AnyCancellable?
    /// 菜单栏面板正开着时不弹
    var isPanelOpen: () -> Bool = { false }

    static var stay: TimeInterval { SessionStore.decisionWait }

    init(store: SessionStore) {
        self.store = store
        store.onAlert = { [weak self] alert in self?.handle(alert) }
        // 已经处理掉的从弹窗里拿掉
        cancellable = store.$sessions.receive(on: RunLoop.main).sink { [weak self] sessions in
            guard let self else { return }
            let still = self.model.waitingIDs.filter { sessions[$0]?.status == .waiting }
            if still != self.model.waitingIDs {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { self.model.waitingIDs = still }
                self.hideIfEmpty()
            }
            if let b = self.model.bannerID, sessions[b] == nil { self.model.bannerID = nil; self.hideIfEmpty() }
        }
    }

    private func handle(_ alert: PopupAlert) {
        guard !isPanelOpen() else { return }
        switch alert {
        case .waiting(let id):
            withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) {
                if !model.waitingIDs.contains(id) { model.waitingIDs.append(id) }
                model.shownAt = Date()
            }
            show()
            hideWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.collapseWaiting() }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.stay, execute: work)
        case .done(let id):
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { model.bannerID = id }
            show()
            bannerWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                withAnimation(.easeOut(duration: 0.25)) { self.model.bannerID = nil }
                self.hideIfEmpty()
            }
            bannerWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
        }
    }

    func collapseWaiting() {
        withAnimation(.easeIn(duration: 0.25)) { model.waitingIDs = [] }
        hideIfEmpty()
    }

    func dismissAll() {
        model.waitingIDs = []
        model.bannerID = nil
        hideIfEmpty()
    }

    private func hideIfEmpty() {
        guard model.waitingIDs.isEmpty, model.bannerID == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.model.waitingIDs.isEmpty, self.model.bannerID == nil else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func show() {
        if panel == nil { panel = makePanel() }
        place()
        panel?.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 384, height: 100),
                            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                            backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false   // 阴影由 SwiftUI 画
        panel.hidesOnDeactivate = false
        let host = NSHostingController(rootView: LanguageRoot(PopupStack(store: store, model: model,
                                                            onCollapse: { [weak self] in self?.collapseWaiting() })))
        host.sizingOptions = [.preferredContentSize]
        panel.contentViewController = host
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        return panel
    }

    /// 贴在屏幕右上角、菜单栏正下方
    private func place() {
        guard let panel, let screen = NSScreen.main else { return }
        let top = screen.visibleFrame.maxY - 4
        let origin = NSPoint(x: screen.frame.maxX - panel.frame.width - 4, y: top - panel.frame.height)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    }
}

private struct PopupStack: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var model: PopupModel
    let onCollapse: () -> Void

    private var waiting: [AgentSession] { model.waitingIDs.compactMap { store.sessions[$0] } }

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            if let front = waiting.first {
                VStack(spacing: 0) {
                    WaitingPopup(store: store, session: front, shownAt: model.shownAt, onCollapse: onCollapse)
                        .zIndex(2)
                    if waiting.count > 1 {
                        let next = waiting[1]
                        Text(L("还有 {0} 条 · {1} {2}", waiting.count - 1, next.agentName, next.status == .waiting ? L("需要你") : ""))
                            .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                            .frame(width: 336, height: 30, alignment: .bottom)
                            .padding(.bottom, 7)
                            .background(UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14)
                                .fill(Color(red: 0.118, green: 0.118, blue: 0.133).opacity(0.94)))
                            .overlay(UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14)
                                .strokeBorder(Color.white.opacity(0.08)))
                            .padding(.top, -18)
                            .zIndex(1)
                            .transition(.opacity)
                    }
                }
                .transition(.asymmetric(insertion: .modifier(active: Drop(on: true), identity: Drop(on: false)),
                                        removal: .opacity.combined(with: .move(edge: .top))))
                .id(front.id)
            }
            if let id = model.bannerID, let s = store.sessions[id] {
                DoneBanner(session: s)
                    .transition(.modifier(active: Drop(on: true), identity: Drop(on: false)))
            }
        }
        .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 30)   // 给阴影留位置
        .frame(width: 388, alignment: .trailing)
        .focusEffectDisabled()
        .environment(\.colorScheme, .dark)
    }
}

/// 从上往下落下来，带一点弹性
private struct Drop: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content.offset(y: on ? -24 : 0).scaleEffect(on ? 0.96 : 1, anchor: .top).opacity(on ? 0 : 1)
    }
}

private struct PopupCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 16).fill(.ultraThinMaterial))
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.063, green: 0.063, blue: 0.07).opacity(0.9)))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 8, y: 6)   // 要小于窗口四周的空白（左右 14、上 8、下 30），超出会被切成灰色硬边
    }
}

private struct WaitingPopup: View {
    @ObservedObject var store: SessionStore
    let session: AgentSession
    let shownAt: Date
    let onCollapse: () -> Void
    @State private var remaining: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AgentLogo(agentName: session.agentName, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("{0} 需要你确认", session.agentName)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                    Text("\(session.project) · \(shortAgo(session.statusSince))").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button(action: onCollapse) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.secondary)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(L("收起（菜单栏图标会继续提醒）"))
            }
            if let cmd = session.waitingCommand {
                CommandBlock(text: cmd)
            } else if let msg = session.waitingMessage {
                Text(msg).font(.system(size: 12)).foregroundStyle(Color(white: 0.77)).lineLimit(3)
            }
            HStack(spacing: 6) {
                DecisionButtons(store: store, session: session, height: 32)
                Spacer()
                Button(L("展开面板")) { onCollapse(); AppActions.showPanel() }
                    .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Color(white: 0.83))
            }
            // 倒计时细线
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Color.white.opacity(0.06)
                    Theme.champagne.frame(width: geo.size.width * remaining)
                }
            }
            .frame(height: 2)
            .padding(.horizontal, -14)
            .padding(.top, 2)
        }
        .padding(.horizontal, 14).padding(.top, 14)
        .frame(width: 360)
        .modifier(PopupCard())
        .onAppear(perform: startCountdown)
        .onChange(of: shownAt) { _, _ in startCountdown() }
    }

    private func startCountdown() {
        let left = max(0, PopupController.stay - Date().timeIntervalSince(shownAt))
        remaining = CGFloat(left / PopupController.stay)
        withAnimation(.linear(duration: left)) { remaining = 0 }
    }
}

private struct DoneBanner: View {
    let session: AgentSession
    var body: some View {
        HStack(spacing: 10) {
            AgentLogo(agentName: session.agentName, size: 28)
            Text(L("{0} 完成了", session.agentName)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text).fixedSize()
            Text(detail).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(1)
            Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.mint)
        }
        .padding(.leading, 8).padding(.trailing, 16)
        .frame(height: 44)
        .frame(maxWidth: 360)
        .background(Capsule().fill(.ultraThinMaterial))
        .background(Capsule().fill(Color(red: 0.063, green: 0.063, blue: 0.07).opacity(0.9)))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 8, y: 5)
        .contentShape(Capsule())
        .onTapGesture { TerminalLauncher.activate(session.terminal) }
    }

    private var detail: String {
        let files = session.editedFiles.isEmpty ? "" : L(" · {0} 个文件", session.editedFiles.count)
        return "\(session.project) \(session.task ?? "")\(files)"
    }
}
