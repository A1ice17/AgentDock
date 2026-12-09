import AppKit
import SwiftUI

/// 置顶缩略浮窗（设计稿 ⑤）：始终在最前、可拖动、不抢焦点。
/// 两种形态：268 宽的列表，或者再缩成贴边竖条（悬停时展开成列表）。
///
/// 形态切换的动画：窗口本身是透明的，而且展开 / 收起时窗口尺寸不变（竖条模式下窗口一直是列表大小，
/// 内容贴右上角），动画只在窗口内部变形——中途改窗口尺寸会让内容跳动、被切出方角。
/// 窗口透明的地方不挡鼠标，点击会穿透到下面。
@MainActor
final class FloatingPanelController {
    private var panel: NSPanel?
    /// 右上角锚点：内容变宽变高时，保持右上角不动（向左、向下长），贴在屏幕右边
    private var anchor: NSPoint?
    /// 内容报上来的尺寸（窗口还没建好时先记下）
    private var size = CGSize(width: 268, height: 120)
    private let store: SessionStore
    var onOpenMain: (() -> Void)?


    init(store: SessionStore) { self.store = store }

    var isVisible: Bool { panel?.isVisible == true }

    func show() {
        if panel == nil { panel = makePanel() }
        if let panel { apply(size, to: panel) }
        panel?.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 268, height: 120),
                            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
                            backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false

        let host = NSHostingController(rootView: LanguageRoot(MiniPanelView(
            store: store,
            onClose: { [weak self] in self?.hide() },
            onSize: { [weak self] size in self?.setSize(size) })))
        host.sizingOptions = []   // 窗口尺寸由下面自己控制
        panel.contentViewController = host

        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            anchor = NSPoint(x: frame.maxX - 24, y: frame.maxY - 160)
        }
        apply(size, to: panel)

        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self, weak panel] _ in
            MainActor.assumeIsolated {
                guard let self, let panel, NSEvent.pressedMouseButtons != 0 else { return }
                self.anchor = NSPoint(x: panel.frame.maxX, y: panel.frame.maxY)
            }
        }
        return panel
    }

    /// 窗口尺寸只跟着「会话多少」变，不跟着展开 / 收起变（见 MiniPanelView.windowSize）
    private func setSize(_ newSize: CGSize) {
        guard newSize.width > 1, newSize.height > 1 else { return }
        size = newSize
        if let panel { apply(newSize, to: panel) }
    }

    private func apply(_ size: CGSize, to panel: NSPanel) {
        guard let anchor else { return }
        let frame = NSRect(x: anchor.x - size.width, y: anchor.y - size.height, width: size.width, height: size.height)
        if frame != panel.frame { panel.setFrame(frame, display: true) }
    }
}



struct MiniPanelView: View {
    @ObservedObject var store: SessionStore
    let onClose: () -> Void
    let onSize: (CGSize) -> Void
    @AppStorage("floatingStrip") private var strip = false
    /// 悬停平台时怎么看会话：side = 左侧弹出子栏（方案 B），inline = 原地展开（方案 A）
    @AppStorage("floatingExpandStyle") private var expandStyle = "side"
    private var inline: Bool { expandStyle == "inline" }
    @State private var hovering = false
    @State private var collapseWork: DispatchWorkItem?
    @Namespace private var ns

    private var rows: [AgentSession] { store.waiting + store.working + Array(store.finished.prefix(6)) }

    /// 按 agent 平台分组：需要你的排最前，其次工作中，再是只有已完成的，最后是接入了但空闲的
    private var groups: [AgentGroup] { AgentGroup.build(rows, connected: store.connectedAgents) }

    // 悬停平台 → 左侧弹出子栏
    @State private var hoveredGroup: String?
    @State private var rowFrames: [String: CGRect] = [:]
    @State private var flyoutHeight: CGFloat = 0
    @State private var clearWork: DispatchWorkItem?
    private static let flyoutWidth: CGFloat = 250
    private static let flyoutGap: CGFloat = 8

    private func hoverGroup(_ name: String?, inside: Bool) {
        clearWork?.cancel()
        if inside {
            if let name, name != hoveredGroup { withAnimation(.easeOut(duration: 0.14)) { hoveredGroup = name } }
        } else {
            let work = DispatchWorkItem { withAnimation(.easeOut(duration: 0.14)) { hoveredGroup = nil } }
            clearWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
    }

    private var flyoutGroup: AgentGroup? {
        guard expanded, !inline, let name = hoveredGroup else { return nil }
        return groups.first { $0.name == name && !$0.sessions.isEmpty }
    }

    private var flyoutTop: CGFloat {
        guard let g = flyoutGroup, let f = rowFrames[g.name] else { return 0 }
        return max(0, f.minY - 6)
    }
    private var expanded: Bool { !strip || hovering }
    private static let morph = Animation.spring(response: 0.38, dampingFraction: 0.86)

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let g = flyoutGroup {
                AgentFlyout(store: store, group: g)
                    .frame(width: Self.flyoutWidth)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { flyoutHeight = $0 }
                    .onHover { hoverGroup(g.name, inside: $0) }
                    .padding(.top, flyoutTop)
                    .padding(.trailing, 268 + Self.flyoutGap)
                    .transition(.opacity.combined(with: .offset(x: 6)))
                    .id(g.name)
            }
            // 两种形态共用一块底板（matchedGeometryEffect），切换时底板从胶囊平滑变成卡片，内容淡入淡出
            if expanded {
                listView
                    .transaction { $0.animation = nil }   // 里面的行不做位置动画，直接以最终布局出现，只整体淡入
                    .background(Glass(radius: 14).matchedGeometryEffect(id: "glass", in: ns))
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { if $0.height > 1 { listSize = $0 } }
                    .transition(.opacity)
            } else {
                stripView
                    .transaction { $0.animation = nil }
                    .background(Glass(radius: 26).matchedGeometryEffect(id: "glass", in: ns))
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { if $0.height > 1 { stripSize = $0 } }
                    .transition(.opacity)
            }
        }
        .onHover { inside in
            guard strip else { return }
            collapseWork?.cancel()
            if inside {
                withAnimation(Self.morph) { hovering = true }
            } else {
                let work = DispatchWorkItem { withAnimation(Self.morph) { hovering = false } }
                collapseWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .coordinateSpace(name: "mini")
        .onAppear {
            // 调试用：截图时让子栏停在某个平台上
            if let name = ProcessInfo.processInfo.environment["AGENTDOCK_DEBUG_FLYOUT"] { hoveredGroup = name }
        }
        // 上面量的是当前显示的形态；列表收起后仍记得它上次多大
        .onChange(of: windowSize, initial: true) { _, size in onSize(size) }
        .focusEffectDisabled()
        .environment(\.colorScheme, .dark)
    }

    @State private var listSize: CGSize = .zero
    @State private var stripSize: CGSize = .zero

    /// 窗口宽度固定 = 列表 + 子栏（子栏不显示时那块是透明的），弹出子栏不用改宽度，内容不会跳；
    /// 竖条模式下要放得下展开后的列表；高度再放得下子栏（只往下长，右上角不动）
    private var windowSize: CGSize {
        let base = strip ? CGSize(width: max(listSize.width, 268), height: max(listSize.height, stripSize.height)) : listSize
        let flyoutBottom = flyoutGroup == nil ? 0 : flyoutTop + flyoutHeight
        if inline { return base }   // 原地展开：列表自己变高，窗口跟着往下长
        return CGSize(width: base.width + Self.flyoutGap + Self.flyoutWidth, height: max(base.height, flyoutBottom))
    }

    // MARK: 列表

    private var listView: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 2) {
                Capsule().fill(Color.white.opacity(0.18)).frame(width: 28, height: 4)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, 52)
                SmallIcon(symbol: strip ? "sidebar.right" : "rectangle.portrait.righthalf.inset.filled",
                          help: strip ? L("固定成列表") : L("缩成贴边竖条")) {
                    withAnimation(Self.morph) { strip.toggle(); hovering = false }
                }
                SmallIcon(symbol: "pin.fill", help: L("取消置顶（在菜单栏面板里点图钉可再打开）"), action: onClose)
            }
            .padding(.horizontal, 4).padding(.top, 2).padding(.bottom, 3)

            if groups.isEmpty {
                Text(L("还没接入任何 agent"))
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 8)
            } else {
                ForEach(groups) { g in
                    let open = inline && expanded && hoveredGroup == g.name && !g.sessions.isEmpty
                    // 平台行和展开的会话算一个悬停区域，鼠标在会话上也不会收起
                    VStack(spacing: 3) {
                        PlatformRow(group: g, highlighted: hoveredGroup == g.name && !g.sessions.isEmpty, open: open)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("mini")) } action: { rowFrames[g.name] = $0 }
                        if open {
                            VStack(spacing: 3) {
                                ForEach(g.sessions) { MiniRow(store: store, session: $0, compact: true) }
                            }
                            .padding(.leading, 12)
                            .overlay(alignment: .leading) {
                                Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1.5).padding(.leading, 4)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .onHover { hoverGroup(g.name, inside: $0) }
                }
            }
        }
        .padding(6)
        .frame(width: 268)
    }

    // MARK: 贴边竖条

    private var stripView: some View {
        VStack(spacing: 8) {
            ForEach(groups.prefix(6)) { GroupRing(group: $0) }
        }
        .padding(.vertical, 8)
        .frame(width: 52)
    }
}

private struct Glass: View {
    let radius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(.ultraThinMaterial)
            .overlay(RoundedRectangle(cornerRadius: radius).fill(Color(red: 0.063, green: 0.063, blue: 0.07).opacity(0.78)))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
    }
}

private struct SmallIcon: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(Color(white: 0.83))
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(hover ? 0.1 : 0)))
        }
        .buttonStyle(.plain).help(help).onHover { hover = $0 }
    }
}

private struct MiniRow: View {
    @ObservedObject var store: SessionStore
    let session: AgentSession
    /// 在平台下面显示时，不再重复平台 logo，换成状态小圆点
    var compact = false

    var body: some View {
        HStack(spacing: 8) {
            if compact {
                Circle().fill(session.status == .waiting ? Theme.champagne : (session.status == .working ? Theme.mint : Color(white: 0.36)))
                    .frame(width: 6, height: 6).padding(.horizontal, 2)
            } else {
                AgentLogo(agentName: session.agentName, size: 20, dimmed: session.status == .done || session.status == .idle)
                    .hop(session.status == .waiting)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(session.project).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(session.status == .done || session.status == .idle ? Color(white: 0.77) : Theme.text)
                    .lineLimit(1)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(subtitleColor).lineLimit(1)
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .background { background }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
        .onTapGesture { TerminalLauncher.activate(session.terminal) }
        .help("\(session.agentName) · \(session.project)")
    }

    @ViewBuilder private var background: some View {
        switch session.status {
        case .waiting: Theme.champagne.opacity(0.08)
        case .working: ZStack { Color.white.opacity(0.03); RowFill(fraction: stepProgress(session)) }
        default: Color.white.opacity(0.03)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch session.status {
        case .waiting:
            if session.canDecide {
                Button(L("批准")) { store.decide(session.id, .allow) }.buttonStyle(SolidButton(primary: true, height: 26))
            } else {
                Button(L("处理")) { store.decide(session.id, .terminal) }.buttonStyle(SolidButton(primary: true, height: 26))
            }
        case .working:
            Text(progressLabel(session)).font(.system(size: 11)).foregroundStyle(Color(white: 0.77))
        default:
            EmptyView()
        }
    }

    private var subtitle: String {
        switch session.status {
        case .waiting: return L("等你确认 ") + (session.waitingCommand ?? session.waitingMessage ?? "")
        case .working: return session.activity ?? session.task ?? L("工作中")
        case .done: return L("完成 · ") + (session.task ?? L("本轮任务"))
        case .idle: return L("空闲")
        }
    }

    private var subtitleColor: Color {
        session.status == .waiting ? Theme.champagne : Theme.secondary
    }
}

// MARK: - 按平台分组

struct AgentGroup: Identifiable {
    let name: String
    let sessions: [AgentSession]
    var id: String { name }

    var waitingCount: Int { sessions.filter { $0.status == .waiting }.count }
    var workingSessions: [AgentSession] { sessions.filter { $0.status == .working } }
    var rank: Int { waitingCount > 0 ? 0 : (!workingSessions.isEmpty ? 1 : (sessions.isEmpty ? 3 : 2)) }

    /// 按 agent 平台分组：需要你的排最前，其次工作中，再是只有已完成的，最后是接入了但空闲的（connected 为空就不列空闲平台）
    static func build(_ sessions: [AgentSession], connected: [AgentKind] = []) -> [AgentGroup] {
        var order: [String] = []
        var map: [String: [AgentSession]] = [:]
        for s in sessions {
            if map[s.agentName] == nil { order.append(s.agentName) }
            map[s.agentName, default: []].append(s)
        }
        var result = order.map { AgentGroup(name: $0, sessions: map[$0]!) }
        for agent in connected where map[agent.displayName] == nil {
            result.append(AgentGroup(name: agent.displayName, sessions: []))
        }
        return result.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element)
    }
    /// 工作中会话的平均进度，铺在平台行的底色上
    var progress: Double {
        let w = workingSessions
        return w.isEmpty ? 0 : w.map(stepProgress).reduce(0, +) / Double(w.count)
    }
}

/// 浮窗里的一行 = 一个 agent 平台
struct PlatformRow: View {
    let group: AgentGroup
    let highlighted: Bool
    var open = false
    /// 主窗口侧边栏里：点一下展开 / 收起；不传就是浮窗里的行为（只有一个会话时跳回终端）
    var onTap: (() -> Void)? = nil
    /// 箭头朝向：浮窗里子栏在左边弹出，侧边栏里在下面展开
    var chevronCollapsed = "chevron.left"

    var body: some View {
        HStack(spacing: 9) {
            AgentLogo(agentName: group.name, size: 22, dimmed: group.rank >= 2)
                .hop(group.waitingCount > 0)
            VStack(alignment: .leading, spacing: 1) {
                Text(group.name).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(group.rank >= 2 ? Color(white: 0.77) : Theme.text).lineLimit(1)
                Text(subtitle).font(.system(size: 11))
                    .foregroundStyle(group.waitingCount > 0 ? Theme.champagne : Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                ForEach(group.sessions.prefix(6)) { s in
                    Circle().fill(dotColor(s.status)).frame(width: 6, height: 6)
                }
            }
            if !group.sessions.isEmpty {
                Image(systemName: open ? "chevron.down" : chevronCollapsed).font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color(white: highlighted ? 0.85 : 0.5))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .background { background }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay {
            if group.waitingCount > 0 {
                RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.champagne.opacity(0.35), lineWidth: 1)
            } else if highlighted {
                RoundedRectangle(cornerRadius: 9).strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if let onTap { onTap(); return }
            // 只有一个会话时，点平台直接跳到它的终端
            if group.sessions.count == 1, let s = group.sessions.first { TerminalLauncher.activate(s.terminal) }
        }
    }

    @ViewBuilder private var background: some View {
        if group.waitingCount > 0 {
            Theme.champagne.opacity(0.08)
        } else if !group.workingSessions.isEmpty {
            ZStack { Color.white.opacity(highlighted ? 0.06 : 0.03); RowFill(fraction: group.progress) }
        } else {
            Color.white.opacity(highlighted ? 0.06 : 0.03)
        }
    }

    private func dotColor(_ s: SessionStatus) -> Color {
        switch s {
        case .waiting: return Theme.champagne
        case .working: return Theme.mint
        default: return Color(white: 0.36)
        }
    }

    private var subtitle: String {
        let n = group.sessions.count
        if n == 0 { return L("空闲") }
        if group.waitingCount > 0 {
            let rest = n - group.waitingCount
            return L("{0} 个需要你", group.waitingCount) + (rest > 0 ? L(" · 还有 {0} 个", rest) : "")
        }
        if let w = group.workingSessions.first {
            return n == 1 ? (w.activity ?? w.task ?? L("工作中")) : L("{0} 个会话 · {1} 个在工作", n, group.workingSessions.count)
        }
        return n == 1 ? L("完成 · ") + (group.sessions[0].task ?? L("本轮任务")) : L("{0} 个会话 · 都已完成", n)
    }
}

/// 悬停平台时，左侧弹出的子栏：这个平台下的每个会话和进度
private struct AgentFlyout: View {
    @ObservedObject var store: SessionStore
    let group: AgentGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                AgentLogo(agentName: group.name, size: 16)
                Text(group.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer()
                Text(L("{0} 个会话", group.sessions.count)).font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 6).padding(.top, 2).padding(.bottom, 4)
            ForEach(group.sessions) { MiniRow(store: store, session: $0, compact: true) }
        }
        .padding(6)
        .background(Glass(radius: 14))
        .environment(\.colorScheme, .dark)
    }
}

/// 竖条里的一个平台：圆环 = 状态 / 平均进度，右下角数字 = 会话数（多于 1 个时）
private struct GroupRing: View {
    let group: AgentGroup
    var body: some View {
        ZStack {
            if group.waitingCount > 0 {
                Circle().stroke(Theme.champagne, lineWidth: 2)
            } else if !group.workingSessions.isEmpty {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 2)
                Circle().trim(from: 0, to: group.progress)
                    .stroke(Theme.mint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.6), value: group.progress)
            } else {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 2)
            }
            AgentLogo(agentName: group.name, size: 26, dimmed: group.rank >= 2)
        }
        .frame(width: 40, height: 40)
        .overlay(alignment: .bottomTrailing) {
            if group.sessions.count > 1 {
                Text("\(group.sessions.count)").font(.system(size: 9, weight: .bold)).monospacedDigit()
                    .foregroundStyle(Color.black)
                    .frame(minWidth: 14, minHeight: 14)
                    .background(Circle().fill(group.waitingCount > 0 ? Theme.champagne : Color(white: 0.85)))
                    .offset(x: 2, y: 2)
            }
        }
        .hop(group.waitingCount > 0)
        .help(L("{0} · {1} 个会话", group.name, group.sessions.count))
    }
}
