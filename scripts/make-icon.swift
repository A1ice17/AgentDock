// 生成 Resources/AppIcon.icns。用法：bash scripts/make-icon.sh
// 设计稿 ⑦：深色圆角方块 + 标志；32px 及以下用方形变体（只留香槟色那格 + 光芒）。
import AppKit

@main
enum MakeIcon {
    static func main() throws {
        let out = URL(fileURLWithPath: CommandLine.arguments[1])  // xxx.iconset
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let specs: [(String, Int)] = [
            ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
            ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
            ("icon_512x512", 512), ("icon_512x512@2x", 1024),
        ]
        for (name, px) in specs {
            try render(px).write(to: out.appendingPathComponent("\(name).png"))
        }
    }

    static func render(_ px: Int) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
        let s = CGFloat(px) / 1024
        // macOS 图标网格：1024 画布里 824 的圆角方块
        let tile = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
        let path = CGPath(roundedRect: tile, cornerWidth: 185 * s, cornerHeight: 185 * s, transform: nil)

        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                  colors: [CGColor(srgbRed: 0x2b / 255.0, green: 0x2b / 255.0, blue: 0x31 / 255.0, alpha: 1),
                                           CGColor(srgbRed: 0x17 / 255.0, green: 0x17 / 255.0, blue: 0x1a / 255.0, alpha: 1)] as CFArray,
                                  locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.1)); ctx.setLineWidth(max(1, 6 * s)); ctx.strokePath()

        let colors = DockMarkDrawing.Colors(base: CGColor(srgbRed: 0x0f / 255.0, green: 0x0f / 255.0, blue: 0x11 / 255.0, alpha: 1),
                                            left: DockMarkDrawing.mint, middle: DockMarkDrawing.champagne,
                                            right: DockMarkDrawing.mint, rays: DockMarkDrawing.champagne)
        if px <= 32 {
            DockMarkDrawing.drawSquare(in: ctx, rect: tile.insetBy(dx: tile.width * 0.14, dy: tile.height * 0.14), colors: colors, flipped: true)
        } else {
            DockMarkDrawing.drawFull(in: ctx, rect: tile.insetBy(dx: tile.width * 0.14, dy: tile.height * 0.14), colors: colors, flipped: true)
        }
        return rep.representation(using: .png, properties: [:])!
    }
}
