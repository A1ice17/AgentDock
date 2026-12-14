import SwiftUI

/// AgentDock 的标志（品牌包 docs/brand 里的 SVG 换成代码画）：字母 D，左边切出一个「▶」。
/// 坐标沿用 SVG 的 viewBox 0 0 136 120，y 向下。
enum DockMarkDrawing {
    static let box = CGRect(x: 0, y: 0, width: 136, height: 120)

    /// D 的外形（左边缘被箭头切开）+ 箭头
    static func path() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: 76, y: 0))
        p.addArc(center: CGPoint(x: 76, y: 60), radius: 60, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
        p.addLine(to: CGPoint(x: 0, y: 120))
        p.addLine(to: CGPoint(x: 60, y: 60))
        p.closeSubpath()
        p.move(to: CGPoint(x: 0, y: 24))
        p.addLine(to: CGPoint(x: 36, y: 60))
        p.addLine(to: CGPoint(x: 0, y: 96))
        p.closeSubpath()
        return p
    }
}

/// 界面里用的标志。`width` 沿用旧版宽标志的参数：高度保持不变（旧版宽高比 592 : 342），宽度按新标志比例算
struct DockMark: View {
    var width: CGFloat = 34
    var base: CGFloat = 0.15  // 旧版的底座亮度，新标志不用，保留参数免得改调用处

    private var height: CGFloat { width * 342 / 592 }

    var body: some View {
        Canvas { context, size in
            let s = min(size.width / DockMarkDrawing.box.width, size.height / DockMarkDrawing.box.height)
            let path = Path(DockMarkDrawing.path()).applying(CGAffineTransform(scaleX: s, y: s))
            context.fill(path, with: .color(Theme.text))
        }
        .frame(width: height * DockMarkDrawing.box.width / DockMarkDrawing.box.height, height: height)
        .accessibilityHidden(true)
    }
}
