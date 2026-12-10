import AppKit
import SwiftUI

enum Theme {
    static let champagne = Color(red: 0.89, green: 0.75, blue: 0.49)   // #e3bf7e 等你
    static let mint = Color(white: 0.9)                                 // 工作中：白（黑曜玻璃版不再用薄荷绿）
    static let text = Color(white: 0.95)
    static let secondary = Color(red: 0.63, green: 0.63, blue: 0.67)   // #a1a1aa
    static let tertiary = Color(red: 0.55, green: 0.55, blue: 0.58)    // #8b8b94
    static let card = Color.white.opacity(0.035)
    static let hairline = Color.white.opacity(0.07)
    static let primaryButton = Color(red: 0.96, green: 0.96, blue: 0.97)
}

/// 从本机已安装的官方 app 读取 logo，读不到就用一个字母方块。
enum AgentIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(for agentName: String) -> NSImage? {
        if let cached = cache[agentName] { return cached }
        let bundleIDs: [String: String] = [
            "Claude Code": "com.anthropic.claudefordesktop",
            "Codex": "com.openai.codex",
            "DeepSeek": "com.deepseek.dsh",
            "Antigravity": "com.google.antigravity",
            "WorkBuddy": "com.tencent.workbuddy.mac",
        ]
        // 没有固定 bundle id 的，按 app 名字找
        let appNames: [String: String] = ["Cursor": "Cursor", "ZCode": "ZCode"]
        // 自定义 agent：登记时指定的 app（bundle id 或 .app 路径）
        let custom = CustomAgents.agent(name: agentName)?.app.flatMap { app -> URL? in
            app.hasSuffix(".app") ? URL(fileURLWithPath: (app as NSString).expandingTildeInPath)
                : NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)
        }
        let url = custom ?? bundleIDs[agentName].flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            ?? appNames[agentName].flatMap { name in
                ["/Applications", FileManager.default.homeDirectoryForCurrentUser.path + "/Applications"]
                    .map { URL(fileURLWithPath: "\($0)/\(name).app") }
                    .first { FileManager.default.fileExists(atPath: $0.path) }
            }
        guard let url else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        cache[agentName] = image
        return image
    }
}

struct AgentLogo: View {
    let agentName: String
    var size: CGFloat = 36
    var dimmed = false
    /// 图形在框里占多大：黑曜玻璃版缩到 78%，彩色 logo 不那么抢眼；菜单栏那种小图标传 1
    var scale: CGFloat = 0.78

    var body: some View {
        Group {
            if let image = AgentIcons.icon(for: agentName) {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: size * 0.25)
                    .fill(Color(white: 0.9))
                    .overlay(Text(String(agentName.prefix(1)))
                        .font(.system(size: size * 0.45, weight: .bold))
                        .foregroundStyle(Color(white: 0.1)))
                    .padding(size * 0.06)
            }
        }
        .frame(width: size * scale, height: size * scale)
        .frame(width: size, height: size)
        .saturation(dimmed ? 0 : 1)
        .opacity(dimmed ? 0.5 : 1)
    }
}

/// 菜单栏上的图标：已接入的各家 logo 叠在一起。
/// 全部空闲 → 都变灰；工作中 → 正常显示；需要你 → 那个 logo 跳起来、加香槟色描边，旁边带数字。
struct MenuBarLabel: View {
    let agents: [(name: String, status: SessionStatus)]
    let waitingCount: Int
    var hopUp = false

    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: -5) {
                ForEach(Array(agents.enumerated()), id: \.offset) { i, a in
                    AgentLogo(agentName: a.name, size: 18, dimmed: a.status == .idle || a.status == .done, scale: 1)
                        .overlay(RoundedRectangle(cornerRadius: 5)
                            .stroke(Theme.champagne, lineWidth: a.status == .waiting ? 1.5 : 0))
                        .offset(y: a.status == .waiting && hopUp ? -2 : 0)
                        .zIndex(Double(agents.count - i))
                }
            }
            if waitingCount > 0 {
                Text("\(waitingCount)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(white: 0.07))
                    .padding(.horizontal, 5)
                    .frame(height: 15)
                    .background(Capsule().fill(Theme.champagne))
            }
        }
        .padding(.horizontal, waitingCount > 0 ? 5 : 1)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(waitingCount > 0 ? 0.18 : 0)))
    }
}
