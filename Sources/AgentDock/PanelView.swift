import AppKit
import SwiftUI

/// 点菜单栏图标弹出的面板（设计稿 ①）
struct PanelView: View {
    @ObservedObject var store: SessionStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 12) {
                header
                if store.sessions.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(store.waiting) { WaitingCard(store: store, session: $0, now: context.date) }
                            if !store.working.isEmpty {
                                SectionLabel(L("工作中"))
                                ForEach(store.working) { WorkingCard(session: $0, now: context.date) }
                            }
                            ForEach(store.finished) { session in
                                FinishedRow(session: session, now: context.date) { store.dismiss(session.id) }
                            }
                        }
                        .padding(.vertical, 1)
                    }
                    .scrollIndicators(.never)
                    .frame(maxHeight: 520)
                    .fixedSize(horizontal: false, vertical: true)
                }
                footer
            }
            .padding(14)
            .frame(width: 400)
        }
        .background(LiquidGlass().padding(-40))
        .focusEffectDisabled()
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    DockMark(width: 26, base: 0.16)
                    Text(L("Agent 监控")).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                }
                HStack(spacing: 0) {
                    Text(L("{0} 个会话 · {1} 个工作中", store.sessions.count, store.working.count))
                    if !store.waiting.isEmpty {
                        Text(L(" · {0} 个需要你", store.waiting.count)).foregroundStyle(Theme.champagne)
                    }
                }
                .font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            HStack(spacing: 2) {
                IconButton(symbol: "pin", help: L("置顶为浮窗")) { AppActions.toggleFloating() }
                Menu {
                    Button(L("打开主窗口")) { AppActions.openMain(.home) }
                    Button(L("接入 Agent…")) { AppActions.openMain(.connect) }
                    Button(L("设置…")) { AppActions.openMain(.settings) }
                    Divider()
                    Button(L("退出 AgentDock")) { NSApp.terminate(nil) }
                } label: {
                    Image(systemName: "gearshape").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                        .frame(width: 28, height: 28)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help(L("设置"))
            }
        }
        .padding(.horizontal, 4)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("还没有会话")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
            Text(store.connectedAgents.isEmpty
                 ? L("还没接入任何 agent。点下面的「接入更多 Agent」。")
                 : L("新开一个 {0} 会话，它会出现在这里。", store.connectedAgents.map(\.displayName).joined(separator: " / ")))
                .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
    }

    private var footer: some View {
        HStack {
            Text(L("本地运行 · 不联网")).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
            Spacer()
            Button(L("+ 接入更多 Agent")) { AppActions.openMain(.connect) }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 4).padding(.top, 8)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}

private struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Theme.secondary)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(hover ? 0.08 : 0)))
        }
        .buttonStyle(.plain).help(help).onHover { hover = $0 }
    }
}

private struct SectionLabel: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.tertiary)
            .padding(.horizontal, 4).padding(.top, 4)
    }
}

private struct CardHeader: View {
    let session: AgentSession
    let trailing: String
    var trailingColor: Color = Theme.secondary
    var body: some View {
        HStack(spacing: 8) {
            Text(session.agentName).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text).fixedSize()
            Text(session.project).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Text(trailing).font(.system(size: 11, weight: .semibold)).foregroundStyle(trailingColor).fixedSize()
        }
    }
}

private struct BadgedLogo: View {
    let session: AgentSession
    var body: some View {
        AgentLogo(agentName: session.agentName, size: 36)
            .overlay(alignment: .bottomTrailing) { StatusDot(status: session.status).offset(x: 2, y: 2) }
    }
}

private struct WaitingCard: View {
    @ObservedObject var store: SessionStore
    let session: AgentSession
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BadgedLogo(session: session).hop(true)
            VStack(alignment: .leading, spacing: 8) {
                CardHeader(session: session, trailing: L("等待确认 · {0}", shortAgo(session.statusSince, now: now)), trailingColor: Theme.champagne)
                if let cmd = session.waitingCommand {
                    Text(L("需要你批准：")).font(.system(size: 13)).foregroundStyle(Theme.text.opacity(0.92))
                    CommandBlock(text: cmd)
                } else {
                    Text(session.waitingMessage ?? L("等待你的操作")).font(.system(size: 13)).foregroundStyle(Theme.text.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    DecisionButtons(store: store, session: session)
                    Spacer()
                    Button(L("查看详情 →")) { AppActions.openMain(.session(session.id)) }
                        .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }
}

private struct WorkingCard: View {
    let session: AgentSession
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BadgedLogo(session: session)
            VStack(alignment: .leading, spacing: 5) {
                CardHeader(session: session, trailing: shortAgo(session.turnStartedAt ?? session.statusSince, now: now))
                if let task = session.task {
                    Text(task).font(.system(size: 13)).foregroundStyle(Theme.text.opacity(0.9)).lineLimit(2)
                }
                HStack(spacing: 0) {
                    Text(session.activity ?? L("工作中")).foregroundStyle(Theme.text.opacity(0.8)).lineLimit(1).truncationMode(.tail)
                    Text(stats).foregroundStyle(Theme.secondary).fixedSize()
                }
                .font(.system(size: 11))
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Theme.card)
        .background(RowFill(fraction: stepProgress(session)))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture { TerminalLauncher.activate(session.terminal) }
        .help(L("回到 {0} 所在的终端", session.agentName))
    }

    private var stats: String {
        var parts = [" · " + progressLabel(session)]
        if !session.editedFiles.isEmpty { parts.append(L("改了 {0} 个文件", session.editedFiles.count)) }
        return parts.joined(separator: " · ")
    }
}

private struct FinishedRow: View {
    let session: AgentSession
    let now: Date
    let onDismiss: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            AgentLogo(agentName: session.agentName, size: 20, dimmed: true)
            Text(summary).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
            Spacer(minLength: 4)
            if hover {
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.tertiary).frame(width: 18, height: 18)
                }
                .buttonStyle(.plain).help(L("从列表移除"))
            } else {
                Text(shortAgo(session.lastEventAt, now: now) + L("前")).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.025)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { TerminalLauncher.activate(session.terminal) }
    }

    private var summary: String {
        if session.status == .idle { return L("{0} · 空闲，等你给任务", session.project) }
        return L("已完成 · {0} {1}", session.project, session.task ?? "")
    }
}

/// 工作中卡片的背景：一道淡薄荷色的光缓慢扫过（主窗口里也在用）
struct ShimmerBackground: View {
    @State private var phase: CGFloat = -0.4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Theme.card
                LinearGradient(colors: [.clear, Theme.mint.opacity(0.12), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: geo.size.width * 0.4)
                    .offset(x: geo.size.width * phase)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: false)) { phase = 1.0 }
        }
    }
}
