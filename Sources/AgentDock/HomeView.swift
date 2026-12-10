import AppKit
import SwiftUI

// 主窗口的「主页」与侧边栏，按设计稿 ⑥ 实现。

enum HomePalette {
    static let window = Color.clear
    static let sidebarTop = Color.clear
    static let sidebarBottom = Color.clear
    static let stage = Color.white.opacity(0.04)
    static let row = Color.white.opacity(0.03)
    static let rowStroke = Color.white.opacity(0.06)
    static let dim = Color(red: 0.42, green: 0.42, blue: 0.45)             // #6b6b74

    /// 每家 agent 的品牌色，用于卡片光晕和背景叠化
    static func tint(for agent: String) -> Color {
        switch agent {
        case "Claude Code": return Color(red: 0.85, green: 0.47, blue: 0.34)
        case "Codex": return Color.white
        case "Gemini CLI": return Color(red: 0.54, green: 0.71, blue: 0.97)
        case "Kimi Code": return Color(red: 0.36, green: 0.62, blue: 1.0)
        case "DeepSeek": return Color(red: 0.30, green: 0.42, blue: 1.0)
        case "Antigravity": return Color(red: 0.26, green: 0.52, blue: 0.96)
        case "Cursor": return Color(white: 0.85)
        case "Copilot CLI": return Color(red: 0.55, green: 0.45, blue: 0.95)
        case "Qwen Code": return Color(red: 0.45, green: 0.36, blue: 0.95)
        case "OpenCode": return Color(white: 0.75)
        default: return Theme.mint
        }
    }
}

/// 等你处理 → 工作中 → 刚完成；同组里等得越久越靠前。
func prioritized(_ sessions: [AgentSession]) -> [AgentSession] {
    func rank(_ s: SessionStatus) -> Int {
        switch s { case .waiting: 0; case .working: 1; case .done: 2; case .idle: 3 }
    }
    return sessions.sorted {
        rank($0.status) != rank($1.status) ? rank($0.status) < rank($1.status) : $0.statusSince < $1.statusSince
    }
}

func shortDuration(_ seconds: TimeInterval) -> String {
    let s = max(0, Int(seconds))
    if s < 60 { return L("{0} 秒", s) }
    if s < 3600 { return L("{0} 分钟", s / 60) }
    return L("{0} 小时 {1} 分", s / 3600, s % 3600 / 60)
}

// MARK: - 侧边栏

enum MainPage: Hashable {
    case home, sessions, session(String), connect, settings
}

struct AppSidebar: View {
    @ObservedObject var store: SessionStore
    @Binding var page: MainPage
    @State private var connectionsVersion = 0
    /// 用户手动展开 / 收起过的平台；没碰过的按默认：有需要你或工作中的展开，只剩完成的收起
    @State private var expandOverride: [String: Bool] = [:]

    /// 侧栏收起成左边一条胶囊；记住用户的选择
    @AppStorage("sidebarCollapsed") private var storedCollapsed = false
    /// 画面用这个 @State 驱动：@AppStorage 的更新是异步回来的，会丢掉 withAnimation，动画就直接跳过
    @State private var collapsed = UserDefaults.standard.bool(forKey: "sidebarCollapsed")
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            content
                .frame(width: Self.width)
                .opacity(collapsed ? 0 : 1)
                .blur(radius: collapsed ? 8 : 0)
                .scaleEffect(x: collapsed && !reduceMotion ? 0.55 : 1, y: 1, anchor: .leading)
                .offset(x: collapsed && !reduceMotion ? -30 : 0)
                .allowsHitTesting(!collapsed)
            SidebarRail(store: store, page: $page) { toggle() }
                .opacity(collapsed ? 1 : 0)
                .blur(radius: collapsed ? 0 : 6)
                .scaleEffect(x: collapsed || reduceMotion ? 1 : 2.4, y: collapsed || reduceMotion ? 1 : 1.03, anchor: .leading)
                .allowsHitTesting(collapsed)
        }
        .frame(width: collapsed ? Self.railWidth : Self.width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        .overlay(alignment: .trailing) { Rectangle().fill(Color.white.opacity(collapsed ? 0 : 0.06)).frame(width: 1) }
        .id(connectionsVersion)
        .onReceive(NotificationCenter.default.publisher(for: .agentDockConnectionsChanged)) { _ in connectionsVersion += 1 }
        .onChange(of: storedCollapsed) { _, v in
            guard v != collapsed else { return }
            withAnimation(railAnimation) { collapsed = v }
        }
    }

    private var railAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.55, dampingFraction: 0.8)
    }

    private func toggle() {
        withAnimation(railAnimation) { collapsed.toggle() }
        storedCollapsed = collapsed
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 9) {
                DockMark(width: 34, base: 0.14)
                Text("AgentDock")
                    .font(.system(size: 17, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                RailToggle(pointsLeft: true) { toggle() }
            }
                .padding(.horizontal, 10)
                .padding(.top, 44)       // 给红绿灯留位置
                .padding(.bottom, 18)

            NavItem(title: L("主页"), icon: "house", selected: page == .home) { page = .home }
            NavItem(title: L("全部会话"), icon: "rectangle.stack", badge: store.sessions.isEmpty ? nil : "\(store.sessions.count)",
                    selected: page == .sessions) { page = .sessions }
            NavItem(title: L("接入 Agent"), icon: "link", trailing: "\(AgentKind.connected.count) / \(AgentKind.allCases.count)",
                    selected: page == .connect) { page = .connect }
            NavItem(title: L("设置"), icon: "gearshape", selected: page == .settings) { page = .settings }

            HStack {
                Text(L("进行中")).font(.system(size: 11, weight: .semibold)).tracking(0.4)
                Spacer()
                Text(L("按平台 · 按紧急排序")).font(.system(size: 11))
            }
            .foregroundStyle(Theme.tertiary)
            .padding(.horizontal, 10)
            .padding(.top, 18).padding(.bottom, 6)

            ScrollView {
                // 平台（大类）→ 会话（小类），和浮窗同一套平台行
                VStack(spacing: 4) {
                    let groups = AgentGroup.build(prioritized(store.all))
                    if groups.isEmpty {
                        Text(L("暂无会话")).font(.system(size: 12)).foregroundStyle(HomePalette.dim)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.top, 4)
                    }
                    ForEach(groups) { g in
                        let open = isOpen(g)
                        PlatformRow(group: g, highlighted: false, open: open,
                                    onTap: { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { expandOverride[g.name] = !open } },
                                    chevronCollapsed: "chevron.right")
                        if open {
                            VStack(spacing: 3) {
                                ForEach(g.sessions) { s in
                                    Button { page = .session(s.id) } label: { SidebarChildRow(session: s, selected: page == .session(s.id)) }
                                        .buttonStyle(.plain)
                                }
                            }
                            .padding(.leading, 9)
                            .overlay(alignment: .leading) { Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1.5) }
                            .padding(.leading, 19).padding(.bottom, 3)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
            }
            .scrollIndicators(.never)

            // 固定宽度：底部这块再怎么展开也不能把整个侧边栏撑宽（撑宽会让整列往左偏、左边被裁掉）
            ConnectedAgentsCard(store: store, width: Self.contentWidth) { page = .connect }
                .frame(width: Self.contentWidth)
                .padding(.top, 8)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(LinearGradient(colors: [HomePalette.sidebarTop, HomePalette.sidebarBottom], startPoint: .top, endPoint: .center))
    }
}

extension AppSidebar {
    static let width: CGFloat = 236
    static let railWidth: CGFloat = 88
    static let contentWidth: CGFloat = width - 24

    private func isOpen(_ g: AgentGroup) -> Bool {
        expandOverride[g.name] ?? (g.rank <= 1)
    }
}

/// 侧栏收起 / 展开的圆形小按钮
private struct RailToggle: View {
    let pointsLeft: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: pointsLeft ? "chevron.left" : "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hover ? Theme.text : Theme.secondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.white.opacity(hover ? 0.12 : 0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hover = $0 }
        .help(pointsLeft ? L("收起侧栏") : L("展开侧栏"))
    }
}

/// 收起后的侧栏：一条竖胶囊，上面是导航图标，下面是各平台的状态环
private struct SidebarRail: View {
    @ObservedObject var store: SessionStore
    @Binding var page: MainPage
    let expand: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Button(action: expand) { DockMark(width: 28, base: 0.14).padding(.top, 2).padding(.bottom, 8) }
                .buttonStyle(.plain).focusEffectDisabled().help(L("展开侧栏"))
            RailIcon(icon: "house", title: L("主页"), selected: page == .home) { page = .home }
            RailIcon(icon: "rectangle.stack", title: L("全部会话"), selected: page == .sessions) { page = .sessions }
            RailIcon(icon: "link", title: L("接入 Agent"), selected: page == .connect) { page = .connect }
            RailIcon(icon: "gearshape", title: L("设置"), selected: page == .settings) { page = .settings }
            Capsule().fill(Color.white.opacity(0.12)).frame(width: 24, height: 1).padding(.vertical, 6)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(AgentGroup.build(prioritized(store.all))) { g in
                        RailAgent(group: g, selected: g.sessions.contains { page == .session($0.id) }) {
                            if let first = g.sessions.first { page = .session(first.id) }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            Spacer(minLength: 6)
            RailToggle(pointsLeft: false, action: expand)
        }
        .padding(.vertical, 12)
        .frame(width: 60)
        .frame(maxHeight: .infinity)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
        .overlay(alignment: .top) {
            Capsule().fill(LinearGradient(colors: [Color.white.opacity(0.14), .clear], startPoint: .leading, endPoint: .trailing))
                .frame(width: 30, height: 1).padding(.top, 1)
        }
        .padding(.leading, 14)
        .padding(.top, 40)        // 给红绿灯留位置
        .padding(.bottom, 14)
    }
}

private struct RailIcon: View {
    let icon: String
    let title: String
    let selected: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.black : (hover ? Theme.text : Color(white: 0.7)))
                .frame(width: 40, height: 40)
                .background(Circle().fill(selected ? Color.white : Color.white.opacity(hover ? 0.08 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hover = $0 }
        .help(title)
    }
}

/// 胶囊里的一个平台：需要你 = 香槟色细圈 + 角上圆点；工作中 = 白色进度环；完成 = 变淡
private struct RailAgent: View {
    let group: AgentGroup
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            ZStack {
                if group.waitingCount > 0 {
                    Circle().strokeBorder(Theme.champagne.opacity(0.7), lineWidth: 1.5)
                } else if !group.workingSessions.isEmpty {
                    Circle().stroke(Color.white.opacity(0.1), lineWidth: 2).padding(2)
                    Circle().trim(from: 0, to: group.progress)
                        .stroke(Theme.mint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(2)
                        .animation(.easeOut(duration: 0.6), value: group.progress)
                } else if selected {
                    Circle().fill(Color.white.opacity(0.08))
                }
                AgentLogo(agentName: group.name, size: 26, dimmed: group.rank >= 2)
            }
            .frame(width: 40, height: 40)
            .opacity(group.rank >= 2 ? 0.55 : 1)
            .overlay(alignment: .topTrailing) {
                if group.waitingCount > 0 {
                    Circle().fill(Theme.champagne).frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color.black.opacity(0.85), lineWidth: 2))
                        .offset(x: -3, y: 3)
                }
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(L("{0} · {1} 个会话", group.name, group.sessions.count))
    }
}

private struct NavItem: View {
    let title: String
    let icon: String
    var badge: String? = nil
    var trailing: String? = nil
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 13)).frame(width: 16)
                    .foregroundStyle(selected ? Theme.text : Theme.secondary)
                Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.text : Color(white: 0.78))
                Spacer()
                if let badge {
                    Text(badge).font(.system(size: 11)).foregroundStyle(Color(white: 0.78))
                        .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                if let trailing {
                    Text(trailing).font(.system(size: 11)).foregroundStyle(HomePalette.dim)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(selected ? 0.08 : (hover ? 0.04 : 0))))
            .overlay(alignment: .leading) {
                if selected {
                    UnevenRoundedRectangle(bottomTrailingRadius: 2, topTrailingRadius: 2)
                        .fill(Theme.text).frame(width: 3, height: 16).offset(x: -12)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hover = $0 }
    }
}

/// 侧边栏里平台下面的一个会话：状态圆点 + 项目名 + 右边的「等你」或进度，工作中的铺薄荷绿进度底色
private struct SidebarChildRow: View {
    let session: AgentSession
    let selected: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 8) {
                Circle().fill(dot).frame(width: 6, height: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.project).font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(session.status == .done || session.status == .idle ? Theme.secondary : Theme.text)
                        .lineLimit(1)
                    if session.status == .waiting {
                        Text(L("{0} · {1}", session.waitingMessage ?? L("等你确认"), clock(ctx.date.timeIntervalSince(session.statusSince))))
                            .font(.system(size: 10.5)).foregroundStyle(Theme.champagne).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                trailing
            }
            .padding(.horizontal, 9).padding(.top, 6).padding(.bottom, 8)
            .frame(minHeight: 34)
            .background {
                if session.status == .waiting {
                    LinearGradient(colors: [Color.white.opacity(0.08), Color.white.opacity(0.04)], startPoint: .leading, endPoint: .trailing)
                } else if session.status == .working {
                    ZStack { Color.white.opacity(0.03); RowFill(fraction: stepProgress(session)) }
                } else {
                    Color.white.opacity(selected ? 0.05 : 0.02)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                session.status == .waiting ? Theme.champagne.opacity(0.22) : (selected ? Color.white.opacity(0.12) : .clear), lineWidth: 1))
            .contentShape(Rectangle())
        }
    }

    private var dot: Color {
        switch session.status {
        case .waiting: Theme.champagne
        case .working: Theme.mint
        default: Color(white: 0.36)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch session.status {
        case .waiting:
            Text(L("等你")).font(.system(size: 10, weight: .bold)).foregroundStyle(Color(white: 0.07))
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4).fill(Theme.champagne))
        case .working:
            Text(progressLabel(session)).font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.mint)
        case .done:
            Text(L("完成")).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        case .idle:
            Text(L("空闲")).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        }
    }

    private func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t)); return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

private struct SidebarSessionRow: View {
    let session: AgentSession
    let selected: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 9) {
                AgentLogo(agentName: session.agentName, size: 24, dimmed: session.status == .done || session.status == .idle)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.champagne, lineWidth: session.status == .waiting ? 1.5 : 0))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(session.project).font(.system(size: 12, weight: session.status == .waiting ? .semibold : .regular))
                            .foregroundStyle(session.status == .done || session.status == .idle ? Theme.secondary : Theme.text)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        trailing
                    }
                    if session.status == .waiting {
                        Text(L("{0} · {1}", session.waitingMessage ?? L("等你确认"), clock(ctx.date.timeIntervalSince(session.statusSince))))
                            .font(.system(size: 11)).foregroundStyle(Theme.champagne).lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(
                session.status == .waiting ? Theme.champagne.opacity(0.22) : (selected ? Color.white.opacity(0.12) : .clear), lineWidth: 1))
        }
    }

    @ViewBuilder private var trailing: some View {
        switch session.status {
        case .waiting:
            Text(L("等你")).font(.system(size: 10, weight: .bold)).foregroundStyle(Color(white: 0.07))
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4).fill(Theme.champagne))
        case .working:
            Text(L("工作中")).font(.system(size: 11)).foregroundStyle(Theme.mint)
        case .done:
            Text(L("完成")).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        case .idle:
            Text(L("空闲")).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        }
    }

    @ViewBuilder private var background: some View {
        switch session.status {
        case .waiting:
            LinearGradient(colors: [Color.white.opacity(0.08), Color.white.opacity(0.04)], startPoint: .leading, endPoint: .trailing)
        case .working:
            ShimmerBackground()
        default:
            Color.white.opacity(selected ? 0.05 : 0)
        }
    }

    private func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t)); return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

/// 侧边栏底部：已接入的 agent，logo 像一叠卡片叠放（和菜单栏图标同一个思路）。
/// 外圈颜色 = 状态（香槟 = 需要你，薄荷绿 = 工作中，没有圈 = 空闲且 logo 变灰），需要你的排最上面、轻轻跳动、带数字角标。
/// 鼠标移上去整排展开，移到哪张哪张抬起；点 + 去接入页。
private struct ConnectedAgentsCard: View {
    @ObservedObject var store: SessionStore
    /// 整块的宽度；叠放和展开的间距按它算，保证一排图标永远放得下
    let width: CGFloat
    let onAdd: () -> Void
    /// 调试：AGENTDOCK_DEBUG_SPREAD=1 时一直保持展开，方便截图检查宽度
    private static let debugSpread = ProcessInfo.processInfo.environment["AGENTDOCK_DEBUG_SPREAD"] != nil
    @State private var spread = debugSpread

    private static let cardSize: CGFloat = 30     // 26 的 logo + 2 的内边距
    private static let plusSize: CGFloat = 26
    private static let textWidth: CGFloat = 62    // 「N 需要你」大约的宽度

    /// 叠放 / 展开时每张卡之间的间距：放不下就叠得更紧
    private func spacing(count n: Int) -> CGFloat {
        guard n > 1 else { return 0 }
        // 左右内边距 20 + 两个 8 的间隔 + ＋ 按钮；展开时不显示文字，把位置让给图标
        let room = width - 20 - 16 - Self.plusSize - (spread ? 0 : Self.textWidth)
        let fit = (room - Self.cardSize * CGFloat(n)) / CGFloat(n - 1)
        return min(spread ? 6 : -11, fit)
    }
    @State private var hovered: String?

    private struct Item: Identifiable {
        let agent: AgentKind
        let waiting: Int
        let working: Int
        var id: String { agent.rawValue }
        var rank: Int { waiting > 0 ? 0 : (working > 0 ? 1 : 2) }
    }

    private var items: [Item] {
        AgentKind.connected.map { agent in
            let mine = store.sessions.values.filter { $0.agentName == agent.displayName }
            return Item(agent: agent, waiting: mine.filter { $0.status == .waiting }.count,
                        working: mine.filter { $0.status == .working }.count)
        }
        .enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element)
    }

    var body: some View {
        let list = items
        let waiting = list.map(\.waiting).reduce(0, +)
        let working = list.filter { $0.working > 0 }.count
        HStack(spacing: 8) {
            HStack(spacing: spacing(count: list.count)) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                    card(item)
                        .zIndex(Double(list.count - i))
                        .offset(y: hovered == item.id ? -3 : 0)
                        .onHover { hovered = $0 ? item.id : (hovered == item.id ? nil : hovered) }
                        .help(item.agent.displayName)
                }
            }
            .onHover { on in withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { spread = on || Self.debugSpread } }

            Group {
                if spread {
                    EmptyView()
                } else if waiting > 0 {
                    Text(L("{0} 需要你", waiting)).foregroundStyle(Theme.champagne)
                } else if working > 0 {
                    Text(L("{0} 家在工作", working)).foregroundStyle(Theme.secondary)
                } else if list.isEmpty {
                    Text(L("还没接入 agent")).foregroundStyle(Theme.tertiary)
                }
            }
            .font(.system(size: 11)).lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onAdd) {
                Text("+").font(.system(size: 13)).foregroundStyle(Theme.tertiary)
                    .frame(width: 26, height: 26)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        .foregroundStyle(Color.white.opacity(0.2)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(L("接入更多 agent"))
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.06)))
    }

    private func card(_ item: Item) -> some View {
        let ring: Color = item.waiting > 0 ? Theme.champagne : (item.working > 0 ? Theme.mint.opacity(0.85) : .clear)
        return AgentLogo(agentName: item.agent.displayName, size: 26, dimmed: item.rank == 2)
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 0.086, green: 0.086, blue: 0.098)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(ring, lineWidth: 1.5))
            .overlay(alignment: .topTrailing) {
                if item.waiting > 0 {
                    Text("\(item.waiting)").font(.system(size: 9, weight: .bold)).foregroundStyle(Color(white: 0.07))
                        .frame(minWidth: 14, minHeight: 14).padding(.horizontal, 2)
                        .background(Capsule().fill(Theme.champagne))
                        .overlay(Capsule().stroke(Color(red: 0.086, green: 0.086, blue: 0.098), lineWidth: 2))
                        .offset(x: 6, y: -6)
                }
            }
            .hop(item.waiting > 0)
    }
}

// MARK: - 主页

struct HomePage: View {
    @ObservedObject var store: SessionStore
    @Binding var page: MainPage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                DeckStage(store: store, page: $page)
                    .frame(height: 184)
                if !store.waiting.isEmpty { needsYou }
                HStack(alignment: .top, spacing: 16) {
                    workingSection.frame(maxWidth: .infinity)
                    feedSection.frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 40)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.automatic)
    }

    private var header: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            HStack(alignment: .firstTextBaseline) {
                Text(L("主页")).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.text)
                Text(Self.dateFormatter.string(from: ctx.date)).font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(HomePalette.dim)
                    .padding(.leading, 8)
                Spacer()
                (Text(L("今天完成 ")) + Text("\(store.todayCompleted)").foregroundColor(Theme.text)
                 + Text(L(" · 改动 ")) + Text("\(store.todayFiles.count)").foregroundColor(Theme.text) + Text(L(" 个文件")))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(Theme.tertiary)
            }
        }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEE M/d · HH:mm"
        return f
    }()

    // 需要你
    private var needsYou: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(L("需要你"))
            ForEach(store.waiting) { s in
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    HStack(spacing: 14) {
                        AgentLogo(agentName: s.agentName, size: 32)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L("{0} {1}", s.project, s.waitingMessage ?? L("等你确认")))
                                .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                            Text(L("{0} · 已等 {1}", s.agentName, shortDuration(ctx.date.timeIntervalSince(s.statusSince))))
                                .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                        }
                        Spacer()
                        Button { page = .session(s.id) } label: { Text(L("详情")) }
                            .buttonStyle(PillButtonStyle(primary: false))
                        Button { TerminalLauncher.activate(s.terminal) } label: { Text(L("去终端处理")) }
                            .buttonStyle(PillButtonStyle(primary: true))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.12)))
                }
            }
        }
    }

    // 工作中
    private var workingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(L("工作中"))
            if store.working.isEmpty {
                EmptyRow(text: L("现在没有 agent 在工作"))
            }
            ForEach(store.working) { s in
                Button { page = .session(s.id) } label: {
                    HStack(spacing: 14) {
                        AgentLogo(agentName: s.agentName, size: 32)
                        VStack(alignment: .leading, spacing: 4) {
                            (Text(s.project).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.text)
                             + Text(L(" · {0}", s.task ?? L("工作中"))).font(.system(size: 14)).foregroundColor(Theme.tertiary))
                                .lineLimit(1)
                            Text(s.activity ?? L("思考中")).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(progressLabel(s)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.mint)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(ShimmerBackground())
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HomePalette.rowStroke))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // 最近动态
    private var feedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(L("最近动态"))
            VStack(spacing: 0) {
                if store.feed.isEmpty {
                    Text(L("还没有动态")).font(.system(size: 12)).foregroundStyle(HomePalette.dim)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10)
                }
                ForEach(Array(store.feed.prefix(8).enumerated()), id: \.element.id) { i, item in
                    HStack(spacing: 12) {
                        Text(Self.timeFormatter.string(from: item.time)).font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(HomePalette.dim)
                        Text("\(item.project) \(item.text)").font(.system(size: 12))
                            .foregroundStyle(item.kind == .waiting ? Theme.champagne : Color(white: 0.78)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) {
                        if i < min(store.feed.count, 8) - 1 { Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1) }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 14).fill(HomePalette.row))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HomePalette.rowStroke))
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()
}

private struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(white: 0.89))
    }
}

private struct EmptyRow: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(HomePalette.dim)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(HomePalette.row))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HomePalette.rowStroke))
    }
}

// MARK: - 叠牌舞台

struct DeckStage: View {
    @ObservedObject var store: SessionStore
    @Binding var page: MainPage
    @State private var focusID: String?
    @State private var hovering = false
    @StateObject private var swipe = SwipeMonitor()

    private var deck: [AgentSession] { Array(prioritized(store.all).prefix(5)) }

    private var focusIndex: Int {
        guard let focusID, let i = deck.firstIndex(where: { $0.id == focusID }) else { return 0 }
        return i
    }

    var body: some View {
        let deck = self.deck
        let f = focusIndex
        let front = deck.indices.contains(f) ? deck[f] : nil

        ZStack(alignment: .topLeading) {
            HomePalette.stage

            // 右侧叠化 logo + 状态色光晕，跟随最前面那张切换
            Color.clear.overlay(alignment: .trailing) {
                if let front {
                    Watermark(session: front)
                        .id(front.id)
                        .transition(.opacity)
                }
            }

            ActivityWave(times: store.eventTimes)
                .frame(height: 46)
                .frame(maxHeight: .infinity, alignment: .bottom)

            if deck.isEmpty {
                emptyState
            } else {
                // 卡片按固定顺序渲染（id 不变），只改位置 → 排序变化时每张都会真的移动
                ZStack(alignment: .leading) {
                    ForEach(Array(deck.enumerated()), id: \.element.id) { idx, s in
                        let p = (idx - f + deck.count) % deck.count
                        DeckCard(session: s, position: p)
                            .onTapGesture {
                                if p == 0 { page = .session(s.id) } else { focus(s.id) }
                            }
                    }
                }
                .frame(width: 136 + CGFloat(max(deck.count - 1, 0)) * 74, height: 136, alignment: .leading)
                .padding(.leading, 24)
                .padding(.top, 24)

                if let front { caption(front, deck: deck, f: f) }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 184, maxHeight: 184, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.white.opacity(0.06)))
        .onHover { hovering = $0; swipe.active = $0 }
        .onAppear {
            swipe.onSwipe = { dir in step(dir) }
            swipe.start()
        }
        .onDisappear { swipe.stop() }
        // 有新会话等你时，自动把它推到最前面
        .onChange(of: store.waiting.map(\.id)) { old, new in
            if let newcomer = new.first(where: { !old.contains($0) }) { focus(newcomer) }
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            step(v.translation.width < 0 ? 1 : -1)
        })
    }

    private func focus(_ id: String) {
        withAnimation(.easeInOut(duration: 0.7)) { focusID = id }
    }

    private func step(_ dir: Int) {
        let deck = self.deck
        guard deck.count > 1 else { return }
        let next = (focusIndex + dir + deck.count) % deck.count
        focus(deck[next].id)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("还没有会话")).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
            Text(HookInstaller.isConnected
                 ? L("已接入 {0}。新开一个会话，它会出现在这里。", AgentKind.connected.map(\.displayName).joined(separator: L("、")))
                 : L("还没接入任何 agent。去「接入 Agent」点一下接入。"))
                .font(.system(size: 12)).foregroundStyle(Theme.secondary)
            if !HookInstaller.isConnected {
                Button(L("去接入")) { page = .connect }.buttonStyle(PillButtonStyle(primary: true)).padding(.top, 6)
            }
        }
        .padding(28)
    }

    private func caption(_ s: AgentSession, deck: [AgentSession], f: Int) -> some View {
        let (tag, color) = Self.tag(for: s.status)
        let prefix = deck.count > 1 ? "\(f + 1) / \(deck.count) · " : ""
        return TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(alignment: .leading, spacing: 6) {
                Text(prefix + tag).font(.system(size: 11, weight: .semibold)).tracking(0.4).foregroundStyle(color)
                Text("\(s.agentName) · \(s.project)").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                Text(Self.describe(s, now: ctx.date)).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .lineLimit(2).frame(minHeight: 34, alignment: .topLeading)
                HStack(spacing: 5) {
                    ForEach(Array(deck.enumerated()), id: \.element.id) { i, d in
                        Capsule().fill(i == f ? color : Color.white.opacity(0.25))
                            .frame(width: i == f ? 18 : 6, height: 6)
                            .contentShape(Rectangle().inset(by: -4))
                            .onTapGesture { focus(d.id) }
                            .help(d.project)
                    }
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: 360, alignment: .leading)
        .padding(.leading, 24 + 136 + CGFloat(max(deck.count - 1, 0)) * 74 + 36)
        .padding(.top, 24)
        .padding(.trailing, 24)
    }

    static func tag(for status: SessionStatus) -> (String, Color) {
        switch status {
        case .waiting: return (L("等你处理"), Theme.champagne)
        case .working: return (L("工作中"), Theme.mint)
        case .done: return (L("刚完成"), Theme.secondary)
        case .idle: return (L("空闲"), Theme.secondary)
        }
    }

    static func describe(_ s: AgentSession, now: Date) -> String {
        switch s.status {
        case .waiting: return L("{0}，已等 {1}", s.waitingMessage ?? L("等你确认"), shortDuration(now.timeIntervalSince(s.statusSince)))
        case .working: return L("{0}\n正在{1}", s.task ?? L("工作中"), s.activity.map { " " + $0 } ?? L("思考"))
        case .done:
            let files = s.editedFiles.isEmpty ? "" : L("，改了 {0} 个文件", s.editedFiles.count)
            return L("{0} 已完成{1}", s.task ?? L("本轮任务"), files)
        case .idle: return L("会话已打开，还没有任务")
        }
    }
}

/// 一张方形卡片：只有 logo。位置 p=0 在最前，往后依次往右后方倾斜、缩小、变暗。
private struct DeckCard: View {
    let session: AgentSession
    let position: Int
    @State private var hop = false
    @State private var drift = false   // 整张卡上下轻轻漂浮
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var p: CGFloat { CGFloat(position) }
    private var isFront: Bool { position == 0 }

    var body: some View {
        ZStack {
            background
            // logo 后面垫一层放大模糊的品牌色光
            if session.status != .done && session.status != .idle {
                Circle().fill(Color.white).frame(width: 110).blur(radius: 40).opacity(0.05)
            }
            if session.status == .working {
                WorkingFill()
            }
            LinearGradient(colors: [Color.white.opacity(0.08), .clear], startPoint: .top, endPoint: .center)
            AgentLogo(agentName: session.agentName, size: 58, dimmed: session.status == .done || session.status == .idle, scale: 1)
                .offset(y: isFront && session.status == .waiting && hop ? -3 : 0)
            if session.status == .waiting {
                Circle().fill(Theme.champagne).frame(width: 8, height: 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(14)
            }
        }
        .frame(width: 136, height: 136)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(
            session.status == .waiting ? Theme.champagne.opacity(0.6) : Color.white.opacity(0.1),
            lineWidth: session.status == .waiting ? 1.5 : 1))
        .shadow(color: .black.opacity(isFront ? 0.6 : 0.45), radius: isFront ? 20 : 11, y: isFront ? 11 : 5)
        .brightness(-Double(p) * 0.07)
        .opacity(1 - Double(p) * 0.14)
        // 立体扇形
        .rotation3DEffect(.degrees(-Double(p) * 14), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.5)
        .rotationEffect(.degrees(Double(p) * 2.5), anchor: .bottom)
        .scaleEffect(1 - p * 0.07, anchor: .leading)
        .offset(x: p * 74, y: isFront ? -4 : 0)
        .zIndex(Double(10 - position))
        // 往前补位的卡依次晚一点启动，到位带回弹
        .animation(.spring(response: 0.6, dampingFraction: 0.68).delay(Double(position) * 0.045), value: position)
        // 被换到最前面的那张：从后面抽出来，划弧线插到前面
        .keyframeAnimator(initialValue: Lift(), trigger: position) { content, v in
            content.offset(y: v.y).rotationEffect(.degrees(v.r))
        } keyframes: { _ in
            KeyframeTrack(\.y) {
                if position == 0 {
                    CubicKeyframe(-66, duration: 0.3)
                    SpringKeyframe(0, duration: 0.5, spring: .bouncy)
                } else if position == 1 {
                    CubicKeyframe(-10, duration: 0.22)
                    SpringKeyframe(0, duration: 0.4)
                } else {
                    CubicKeyframe(0, duration: 0.01)
                }
            }
            KeyframeTrack(\.r) {
                if position == 0 {
                    CubicKeyframe(-5, duration: 0.3)
                    SpringKeyframe(0, duration: 0.5)
                } else {
                    CubicKeyframe(0, duration: 0.01)
                }
            }
        }
        .onAppear {
            guard !reduceMotion, session.status == .waiting else { return }
            withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { hop = true }
        }
        .offset(y: drift ? -4 : 0)
        .onAppear {
            guard !reduceMotion else { return }
            // 每张卡节奏错开，像一叠悬着的卡片
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true).delay(Double(position) * 0.3)) { drift = true }
        }
        .help("\(session.agentName) · \(session.project)")
    }

    private struct Lift { var y: CGFloat = 0; var r: Double = 0 }

    @ViewBuilder private var background: some View {
        switch session.status {
        case .waiting: Color(red: 0.133, green: 0.114, blue: 0.082)
        case .working: Color(red: 0.09, green: 0.094, blue: 0.106)
        default: Color(red: 0.085, green: 0.085, blue: 0.095)
        }
    }
}

/// 工作中：薄荷色从底部往上铺，顶边一条亮线，缓慢起伏表示「还在进行」。
private struct WorkingFill: View {
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Theme.mint.opacity(0.45).frame(height: 1.5)
                Theme.mint.opacity(0.07).frame(height: geo.size.height * (up ? 0.62 : 0.48))
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { up = true }
        }
    }
}

/// 舞台右侧：放大、倾斜、单色的 logo 叠化在后面，加状态色光晕。
private struct Watermark: View {
    let session: AgentSession

    var body: some View {
        let (_, color) = DeckStage.tag(for: session.status)
        ZStack(alignment: .trailing) {
            RadialGradient(colors: [Color.white.opacity(0.035), .clear],
                           center: .center, startRadius: 0, endRadius: 240)
                .frame(width: 520, height: 460)
                .offset(x: 140, y: -60)
            AgentLogo(agentName: session.agentName, size: 300)
                .saturation(0)
                .brightness(0.25)
                .opacity(0.09)
                .rotationEffect(.degrees(14))
                .offset(x: 60)
        }
        .frame(width: 420, height: 184, alignment: .trailing)
        .allowsHitTesting(false)
    }
}

/// 舞台底边：最近 12 小时的事件密度，画成一条很淡的波形。
private struct ActivityWave: View {
    let times: [Date]

    var body: some View {
        GeometryReader { geo in
            let buckets = Self.buckets(times)
            let maxV = max(buckets.max() ?? 1, 1)
            let pts: [CGPoint] = buckets.enumerated().map { i, v in
                CGPoint(x: geo.size.width * CGFloat(i) / CGFloat(max(buckets.count - 1, 1)),
                        y: geo.size.height - 4 - (geo.size.height - 10) * CGFloat(v) / CGFloat(maxV))
            }
            ZStack(alignment: .bottomTrailing) {
                Self.smooth(pts, closeTo: geo.size.height).fill(Theme.mint.opacity(0.035))
                Self.smooth(pts, closeTo: nil).stroke(Theme.mint.opacity(0.3), lineWidth: 1.2)
                Text(L("最近 12 小时的活跃度")).font(.system(size: 10)).foregroundStyle(HomePalette.dim)
                    .padding(.trailing, 14).padding(.bottom, 8)
            }
        }
        .allowsHitTesting(false)
    }

    static func buckets(_ times: [Date]) -> [Int] {
        let count = 36, span: TimeInterval = 12 * 3600
        let start = Date().addingTimeInterval(-span)
        var b = Array(repeating: 0, count: count)
        for t in times where t >= start {
            let i = min(count - 1, Int(t.timeIntervalSince(start) / span * Double(count)))
            b[i] += 1
        }
        return b
    }

    static func smooth(_ pts: [CGPoint], closeTo bottom: CGFloat?) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let mid = (a.x + b.x) / 2
            path.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
        }
        if let bottom, let last = pts.last {
            path.addLine(to: CGPoint(x: last.x, y: bottom))
            path.addLine(to: CGPoint(x: first.x, y: bottom))
            path.closeSubpath()
        }
        return path
    }
}

/// 鼠标在舞台上时，触控板左右滑动切换卡片。
@MainActor
final class SwipeMonitor: ObservableObject {
    var active = false
    var onSwipe: ((Int) -> Void)?
    private var monitor: Any?
    private var accumulated: CGFloat = 0
    private var lastFire = Date.distantPast

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.active, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return event }
            self.accumulated += event.scrollingDeltaX
            if abs(self.accumulated) > 40, Date().timeIntervalSince(self.lastFire) > 0.45 {
                self.onSwipe?(self.accumulated < 0 ? 1 : -1)
                self.accumulated = 0
                self.lastFire = Date()
            }
            if event.phase == .ended || event.phase == .cancelled { self.accumulated = 0 }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
