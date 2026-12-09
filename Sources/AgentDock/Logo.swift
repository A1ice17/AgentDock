import SwiftUI

/// AgentDock 的标志（logo 包里的 SVG 换成代码画）：三格 dock，中间香槟色那格「冒光」。
/// 坐标沿用 SVG 的 viewBox，y 向下。`scripts/make-icon.swift` 也用这里的画法生成 app 图标。
enum DockMarkDrawing {
    struct Colors {
        var base: CGColor
        var left: CGColor
        var middle: CGColor
        var right: CGColor
        var rays: CGColor
    }

    static let mint = CGColor(srgbRed: 0x74 / 255.0, green: 0xd3 / 255.0, blue: 0xad / 255.0, alpha: 1)
    static let champagne = CGColor(srgbRed: 0xe3 / 255.0, green: 0xbf / 255.0, blue: 0x7e / 255.0, alpha: 1)

    /// 深色界面上用：底座比原版 #181818 提亮一点，否则和背景糊在一起
    static func onDark(base: CGFloat = 0.15) -> Colors {
        Colors(base: CGColor(gray: base, alpha: 1), left: mint, middle: champagne, right: mint, rays: champagne)
    }

    /// 完整标志的 viewBox（宽高比约 1.73 : 1）
    static let fullBox = CGRect(x: 70, y: 186, width: 592, height: 342)
    /// 方形变体（小尺寸用）：只留香槟色那格 + 光芒
    static let squareBox = CGRect(x: 215, y: 176, width: 300, height: 300)

    /// 在 rect 里画完整标志（等比缩放、居中）。flipped = true 表示 context 的 y 向上（AppKit / 位图）
    static func drawFull(in ctx: CGContext, rect: CGRect, colors: Colors, rays: Bool = true, flipped: Bool = false) {
        withBox(fullBox, in: ctx, rect: rect, flipped: flipped) {
            ctx.setFillColor(colors.base)
            ctx.addPath(CGPath(roundedRect: CGRect(x: 74, y: 286, width: 583, height: 236), cornerWidth: 67, cornerHeight: 67, transform: nil))
            ctx.fillPath()
            for (x, c) in [(112.0, colors.left), (279.0, colors.middle), (446.0, colors.right)] {
                let tile = CGPath(roundedRect: CGRect(x: x, y: 294, width: 172, height: 180), cornerWidth: 50, cornerHeight: 50, transform: nil)
                ctx.setFillColor(c)
                ctx.addPath(tile); ctx.fillPath()
                ctx.setStrokeColor(colors.base); ctx.setLineWidth(12)
                ctx.addPath(tile); ctx.strokePath()
            }
            if rays {
                ray(ctx, CGRect(x: 357, y: 194, width: 32, height: 68), angle: 0, color: colors.rays)
                ray(ctx, CGRect(x: 314, y: 224, width: 30, height: 64), angle: -45, center: CGPoint(x: 329, y: 256), color: colors.rays)
                ray(ctx, CGRect(x: 402, y: 224, width: 30, height: 64), angle: 45, center: CGPoint(x: 417, y: 256), color: colors.rays)
            }
        }
    }

    static func drawSquare(in ctx: CGContext, rect: CGRect, colors: Colors, flipped: Bool = false) {
        withBox(squareBox, in: ctx, rect: rect, flipped: flipped) {
            ctx.setFillColor(colors.middle)
            ctx.addPath(CGPath(roundedRect: CGRect(x: 279, y: 294, width: 172, height: 172), cornerWidth: 50, cornerHeight: 50, transform: nil))
            ctx.fillPath()
            ray(ctx, CGRect(x: 349, y: 186, width: 32, height: 76), angle: 0, color: colors.rays)
            ray(ctx, CGRect(x: 300, y: 214, width: 30, height: 70), angle: -45, center: CGPoint(x: 315, y: 249), color: colors.rays)
            ray(ctx, CGRect(x: 400, y: 214, width: 30, height: 70), angle: 45, center: CGPoint(x: 415, y: 249), color: colors.rays)
        }
    }

    private static func withBox(_ box: CGRect, in ctx: CGContext, rect: CGRect, flipped: Bool, _ body: () -> Void) {
        let scale = min(rect.width / box.width, rect.height / box.height)
        let w = box.width * scale, h = box.height * scale
        ctx.saveGState()
        if flipped {
            // y 向上的 context：先翻转成 y 向下再画
            ctx.translateBy(x: rect.midX - w / 2, y: rect.midY + h / 2)
            ctx.scaleBy(x: scale, y: -scale)
        } else {
            ctx.translateBy(x: rect.midX - w / 2, y: rect.midY - h / 2)
            ctx.scaleBy(x: scale, y: scale)
        }
        ctx.translateBy(x: -box.minX, y: -box.minY)
        body()
        ctx.restoreGState()
    }

    private static func ray(_ ctx: CGContext, _ r: CGRect, angle: CGFloat, center: CGPoint? = nil, color: CGColor) {
        ctx.saveGState()
        if let center, angle != 0 {
            ctx.translateBy(x: center.x, y: center.y)
            ctx.rotate(by: angle * .pi / 180)
            ctx.translateBy(x: -center.x, y: -center.y)
        }
        ctx.setFillColor(color)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: r.width / 2, cornerHeight: r.width / 2, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()
    }
}

/// 界面里用的标志：宽度给定，高度按比例
struct DockMark: View {
    var width: CGFloat = 34
    var base: CGFloat = 0.15

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                DockMarkDrawing.drawFull(in: cg, rect: CGRect(origin: .zero, size: size), colors: DockMarkDrawing.onDark(base: base))
            }
        }
        .frame(width: width, height: width * DockMarkDrawing.fullBox.height / DockMarkDrawing.fullBox.width)
        .accessibilityHidden(true)
    }
}
