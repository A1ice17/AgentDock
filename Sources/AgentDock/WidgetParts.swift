import AppKit
import SwiftUI

// 菜单栏面板、置顶浮窗、弹窗共用的小部件。

/// 全局动作：打开主窗口某一页、切换浮窗、展开菜单栏面板。由 AppDelegate 填上。
@MainActor
enum AppActions {
    static var openMain: (MainPage) -> Void = { _ in }
    static var toggleFloating: () -> Void = {}
    static var showPanel: () -> Void = {}
    static var showOnboarding: () -> Void = {}
}

extension Notification.Name {
    static let agentDockOpenPage = Notification.Name("agentDockOpenPage")
}

/// 进度：agent 通过 MCP 报了「第几步 / 共几步」就用真实值；
/// 没报的话按已经做了多少步估一个「走了多远」，只用来铺背景，不显示百分比。
func stepProgress(_ s: AgentSession) -> Double {
    if let total = s.reportedTotal, total > 0 {
        return max(0.04, min(1, Double(s.reportedDone ?? 0) / Double(total)))
    }
    guard s.status == .working else { return s.status == .done ? 1 : 0 }
    return max(0.06, min(0.92, 1 - exp(-Double(s.toolCount) / 14)))
}

/// 行尾的进度文字：有真实进度显示「4 / 7」，否则「N 步」
func progressLabel(_ s: AgentSession) -> String {
    if let total = s.reportedTotal, total > 0 { return "\(s.reportedDone ?? 0) / \(total)" }
    return L("{0} 步", s.toolCount)
}

func shortAgo(_ date: Date, now: Date = Date()) -> String {
    let sec = max(0, Int(now.timeIntervalSince(date)))
    if sec < 10 { return L("刚刚") }
    if sec < 60 { return L("{0} 秒", sec) }
    if sec < 3600 { return L("{0} 分钟", sec / 60) }
    return L("{0} 小时", sec / 3600)
}

/// 行底部的进度：一条细轨道，白色从淡到亮铺到 fraction，前端一个亮点加一小团点阵光晕；
/// 一道高光沿着进度反复扫过，表示「还在跑」。
struct RowFill: View {
    let fraction: Double
    var tint: Color = .white
    var inset: CGFloat = 10
    @State private var sweep: CGFloat = -0.3
    @State private var breathe = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let track = max(0, geo.size.width - inset * 2)
            let w = track * fraction
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.07)).frame(width: track, height: 2)
                Capsule()
                    .fill(LinearGradient(colors: [tint.opacity(0.12), tint.opacity(0.55), tint], startPoint: .leading, endPoint: .trailing))
                    .frame(width: w, height: 2)
                    .overlay(alignment: .leading) {
                        // 扫过的高光，只在已走过的部分里
                        LinearGradient(colors: [.clear, Color.white.opacity(0.9), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: max(w * 0.35, 12), height: 2)
                            .offset(x: w * sweep)
                    }
                    .clipShape(Capsule())
                    .shadow(color: tint.opacity(0.35), radius: 3)
                // 点阵光晕
                DotHalo().frame(width: 34, height: 14)
                    .opacity(breathe ? 0.85 : 0.45)
                    .offset(x: w - 17)
                // 前端亮点
                Circle().fill(Color.white).frame(width: 4, height: 4)
                    .shadow(color: .white.opacity(0.9), radius: 3)
                    .shadow(color: tint.opacity(0.4), radius: 7)
                    .scaleEffect(breathe ? 1.35 : 1)
                    .offset(x: w - 2)
            }
            .frame(height: 14)
            .offset(x: inset)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, -3)   // 线贴着行底（离底 4pt），不压到第二行小字；光晕多出去的部分被行的圆角裁掉
            .animation(.easeOut(duration: 0.6), value: fraction)
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.timingCurve(0.45, 0, 0.25, 1, duration: 2.2).repeatForever(autoreverses: false)) { sweep = 1.1 }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { breathe = true }
        }
    }
}

/// 一小团点阵：中间亮、往外淡
private struct DotHalo: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 3
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            var y: CGFloat = 1
            while y < size.height {
                var x: CGFloat = 1
                while x < size.width {
                    let dx = (x - c.x) / (size.width / 2), dy = (y - c.y) / (size.height / 2)
                    let d = (dx * dx + dy * dy).squareRoot()
                    if d < 1 {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 0.6, y: y - 0.6, width: 1.2, height: 1.2)),
                                 with: .color(.white.opacity(Double(1 - d) * 0.9)))
                    }
                    x += step
                }
                y += step
            }
        }
    }
}

/// 需要你时 logo 一直轻轻跳。
struct Hop: ViewModifier {
    let active: Bool
    var height: CGFloat = 3
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: active && up ? -height : 0)
            .onAppear { start() }
            .onChange(of: active) { _, _ in start() }
    }

    private func start() {
        guard active, !reduceMotion else { up = false; return }
        withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { up = true }
    }
}

extension View {
    func hop(_ active: Bool, height: CGFloat = 3) -> some View { modifier(Hop(active: active, height: height)) }
}

/// logo 右下角的小状态点
struct StatusDot: View {
    let status: SessionStatus
    var body: some View {
        Circle().fill(status == .waiting ? Theme.champagne : (status == .working ? Theme.mint : Theme.tertiary))
            .frame(width: 9, height: 9)
            .overlay(Circle().stroke(Color(white: 0.08), lineWidth: 2))
    }
}

/// 贴边竖条里的一个：logo + 外圈进度环
struct RingLogo: View {
    let session: AgentSession
    var body: some View {
        ZStack {
            switch session.status {
            case .waiting:
                Circle().stroke(Theme.champagne, lineWidth: 2)
            case .working:
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 2)
                Circle().trim(from: 0, to: stepProgress(session))
                    .stroke(Theme.mint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.6), value: stepProgress(session))
            default:
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 2)
            }
            AgentLogo(agentName: session.agentName, size: 26, dimmed: session.status == .done || session.status == .idle)
        }
        .frame(width: 40, height: 40)
        .hop(session.status == .waiting)
        .help("\(session.agentName) · \(session.project)")
    }
}

/// 白底主按钮 / 灰底次按钮
struct SolidButton: ButtonStyle {
    var primary = true
    var height: CGFloat = 30
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: height < 28 ? 11 : 12, weight: primary ? .semibold : .regular))
            .foregroundStyle(primary ? Color(white: 0.07) : Theme.text)
            .padding(.horizontal, height < 28 ? 12 : 16)
            .frame(height: height)
            .background(Capsule().fill(primary ? Theme.primaryButton : Color.white.opacity(0.1)))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// 批准 / 拒绝；hook 没挂着等结果的（比如 Gemini、或已超时）就只给「去终端处理」
struct DecisionButtons: View {
    @ObservedObject var store: SessionStore
    let session: AgentSession
    var height: CGFloat = 30

    var body: some View {
        HStack(spacing: 6) {
            if session.canDecide {
                Button(L("批准")) { store.decide(session.id, .allow) }.buttonStyle(SolidButton(primary: true, height: height))
                Button(L("拒绝")) { store.decide(session.id, .deny) }.buttonStyle(SolidButton(primary: false, height: height))
            } else {
                Button(L("去终端处理")) { store.decide(session.id, .terminal) }.buttonStyle(SolidButton(primary: true, height: height))
            }
        }
    }
}

/// 等你批准的命令，用等宽字体放在一个浅色块里
struct CommandBlock: View {
    let text: String
    var body: some View {
        Text(text.hasPrefix("/") ? text : "$ " + text)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Color(white: 0.9))
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
    }
}

/// 窗口后面的模糊：透过窗口看到的桌面
struct BehindWindowBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// 黑曜液态玻璃：上面纯黑，往下逐渐透出模糊的桌面；顶边一道细高光，四周一圈很淡的亮边。
struct LiquidGlass: View {
    var radius: CGFloat = 0
    var body: some View {
        ZStack {
            BehindWindowBlur(material: .fullScreenUI)
            LinearGradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black.opacity(0.93), location: 0.4),
                .init(color: Color(white: 0.05).opacity(0.38), location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .overlay(alignment: .top) {
            LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1)
                .mask(LinearGradient(colors: [.clear, .white, .white, .clear], startPoint: .leading, endPoint: .trailing))
        }
    }
}
