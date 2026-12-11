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
    /// 贴边（灵动岛）状态，和视图共享
    let dock = DockModel()
    private var dragging = false
    /// 贴边时岛的位置：左右边记岛身顶部，顶部记岛的中心
    private var dockTop: CGFloat?
    private var dockCenterX: CGFloat?
    private var clickMonitor: Any?
    private static let snapDistance: CGFloat = 24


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
            dock: dock,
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
                if self.dock.edge == nil { self.anchor = NSPoint(x: panel.frame.maxX, y: panel.frame.maxY) }
                if !self.dragging {
                    self.dragging = true
                    self.dock.open = false
                    self.waitForDragEnd()
                }
            }
        }
        dock.undock = { [weak self] in self?.undock() }
        // 贴边展开时，点别的地方就收回
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.dock.open else { return }
                withAnimation(MiniPanelView.morph) { self.dock.open = false }
            }
        }
        if dock.edge == .top, let screen = panel.screen ?? NSScreen.main, Self.notchSize(of: screen) != nil {
            dock.edge = .right   // 以前贴在刘海屏顶部的，改到右边
            apply(size, to: panel)
        }
        if dock.edge == .top { panel.level = .statusBar }
        return panel
    }

    // MARK: 贴边吸附

    /// 窗口拖动由系统接管，收不到 mouseUp，这里轮询鼠标松开
    private func waitForDragEnd() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            if NSEvent.pressedMouseButtons != 0 { self.waitForDragEnd(); return }
            self.dragging = false
            self.finishDrag()
        }
    }

    /// 松手时：离屏幕右 / 左 / 上边 24pt 内就吸进去；贴着边被拖远了就恢复普通浮窗
    private func finishDrag() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let rect = visibleIslandRect(in: panel)
        let sf = screen.frame, vf = screen.visibleFrame
        var target: DockEdge?
        if sf.maxX - rect.maxX < Self.snapDistance { target = .right }
        else if rect.minX - sf.minX < Self.snapDistance { target = .left }
        // 刘海屏顶部中间是刘海，岛和它放一起不好看，所以有刘海的屏幕只能贴左右
        else if vf.maxY - rect.maxY < Self.snapDistance && Self.notchSize(of: screen) == nil { target = .top }

        guard let target else {
            if dock.edge != nil {
                // 拖离边缘：变回普通胶囊，留在松手的位置
                anchor = NSPoint(x: rect.minX + DockModel.stripWidth, y: rect.maxY)
                withAnimation(MiniPanelView.morph) { dock.edge = nil }
                panel.level = .floating
                apply(size, to: panel)
            }
            return
        }
        // 吸进去：窗口先瞬间贴到边上，内容从原来的位置弹簧回弹到边缘
        var offset = CGSize.zero
        switch target {
        case .right: offset.width = -(sf.maxX - rect.maxX)
        case .left: offset.width = rect.minX - sf.minX
        case .top: offset.height = sf.maxY - rect.maxY
        }
        dockTop = min(rect.maxY, vf.maxY - DockModel.fillet)
        dockCenterX = rect.midX
        UserDefaults.standard.set(true, forKey: "floatingStrip")
        dock.settled = false
        dock.snap = offset
        dock.edge = target
        panel.level = target == .top ? .statusBar : .floating
        apply(size, to: panel)
        DispatchQueue.main.async { [weak self] in
            withAnimation(.spring(response: 0.5, dampingFraction: 0.62)) {
                self?.dock.snap = .zero
                self?.dock.settled = true
            }
        }
    }

    /// 刘海屏顶部中间被挡住的那块：宽 = 屏幕宽 - 左右两侧可用区域，高 = 顶部安全区。只用来判断有没有刘海
    static func notchSize(of screen: NSScreen) -> CGSize? {
        guard screen.safeAreaInsets.top > 0,
              let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
        let width = screen.frame.width - left.width - right.width
        guard width > 20 else { return nil }
        return CGSize(width: width, height: screen.safeAreaInsets.top)
    }

    /// 岛（或胶囊 / 列表）现在在屏幕上的位置
    private func visibleIslandRect(in panel: NSPanel) -> NSRect {
        let f = panel.frame
        let strip = UserDefaults.standard.bool(forKey: "floatingStrip")
        let w = strip ? DockModel.stripWidth : 268
        let h = max(dock.stripLength, 52)
        switch dock.edge {
        case .right: return NSRect(x: f.maxX - w, y: f.maxY - DockModel.fillet - h, width: w, height: h)
        case .left: return NSRect(x: f.minX, y: f.maxY - DockModel.fillet - h, width: w, height: h)
        case .top: return NSRect(x: f.midX - h / 2, y: f.maxY - DockModel.stripWidth, width: h, height: DockModel.stripWidth)
        case nil: return NSRect(x: f.maxX - w, y: f.maxY - h, width: w, height: h)
        }
    }

    /// 列表里点「固定成列表」：离开边缘，在旁边展开成普通列表
    private func undock() {
        guard let panel, let screen = panel.screen ?? NSScreen.main, let edge = dock.edge else { return }
        let sf = screen.frame, vf = screen.visibleFrame
        let top = dockTop ?? panel.frame.maxY
        switch edge {
        case .right: anchor = NSPoint(x: sf.maxX - Self.snapDistance - 8, y: top)
        case .left: anchor = NSPoint(x: sf.minX + Self.snapDistance + 8 + 268, y: top)
        case .top: anchor = NSPoint(x: (dockCenterX ?? sf.midX) + 134, y: vf.maxY - Self.snapDistance - 8)
        }
        dock.open = false
        dock.edge = nil
        panel.level = .floating
        UserDefaults.standard.set(false, forKey: "floatingStrip")
        apply(size, to: panel)
    }

    /// 窗口尺寸只跟着「会话多少」变，不跟着展开 / 收起变（见 MiniPanelView.windowSize）
    private func setSize(_ newSize: CGSize) {
        guard newSize.width > 1, newSize.height > 1 else { return }
        size = newSize
        // 拖动中不改窗口：否则会把窗口拽回拖动前的位置，松手后 finishDrag 会再摆一次
        guard !dragging else { return }
        if let panel { apply(newSize, to: panel) }
    }

    private func apply(_ size: CGSize, to panel: NSPanel) {
        guard let anchor else { return }
        var frame = NSRect(x: anchor.x - size.width, y: anchor.y - size.height, width: size.width, height: size.height)
        if let edge = dock.edge, let screen = panel.screen ?? NSScreen.main {
            let sf = screen.frame, vf = screen.visibleFrame
            // 左右贴边：窗口顶 = 岛身顶 + 上面的内凹圆角；不超出菜单栏，也不掉出屏幕底
            let top = min(max((dockTop ?? anchor.y) + DockModel.fillet, vf.minY + size.height), vf.maxY)
            switch edge {
            case .right: frame.origin = NSPoint(x: sf.maxX - size.width, y: top - size.height)
            case .left: frame.origin = NSPoint(x: sf.minX, y: top - size.height)
            case .top:
                let cx = min(max(dockCenterX ?? sf.midX, sf.minX + size.width / 2), sf.maxX - size.width / 2)
                frame.origin = NSPoint(x: cx - size.width / 2, y: sf.maxY - size.height)
            }
        }
        if frame != panel.frame { panel.setFrame(frame, display: true) }
    }
}



struct MiniPanelView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var dock: DockModel
    let onClose: () -> Void
    let onSize: (CGSize) -> Void
    @AppStorage("floatingStrip") private var strip = false
    /// 悬停平台时怎么看会话：side = 左侧弹出子栏（方案 B），inline = 原地展开（方案 A）
    @AppStorage("floatingExpandStyle") private var expandStyle = "side"
    /// 贴边时只用原地展开：子栏会朝屏幕外弹
    private var inline: Bool { expandStyle == "inline" || dock.edge != nil }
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
    /// 贴边时点开的列表也算展开：鼠标放在平台上能看到它下面的会话
    private var expanded: Bool { !strip || hovering || dock.open }
    static let morph = Animation.spring(response: 0.38, dampingFraction: 0.86)

    var body: some View {
        Group {
            if let edge = dock.edge { dockedBody(edge) } else { freeBody }
        }
        // 上面量的是当前显示的形态；列表收起后仍记得它上次多大
        .onChange(of: windowSize, initial: true) { _, size in onSize(size) }
        .onChange(of: stripSize) { _, s in dock.stripLength = s.height }
        .modifier(WindowDrag())
        .focusEffectDisabled()
        .environment(\.colorScheme, .dark)
    }

    private var freeBody: some View {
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
    }

    // MARK: 贴边（灵动岛）

    @State private var closeWork: DispatchWorkItem?

    /// 贴在屏幕边上的岛：收起时是一列状态环，点一下变形成列表；贴边那侧是平的，两端和屏幕边融出内凹圆角
    @ViewBuilder private func dockedBody(_ edge: DockEdge) -> some View {
        let f = dock.settled ? DockModel.fillet : 0
        let alignment: Alignment = edge == .right ? .topTrailing : edge == .left ? .topLeading : .top
        ZStack(alignment: alignment) {
            if dock.open {
                listView
                    .transaction { $0.animation = nil }
                    .background(island(edge, radius: 18, fillet: f).matchedGeometryEffect(id: "island", in: ns))
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { if $0.height > 1 { listSize = $0 } }
                    .transition(.opacity)
            } else {
                Group {
                    if edge == .top { topStripView } else { stripView }
                }
                .transaction { $0.animation = nil }
                .background(island(edge, radius: 26, fillet: f).matchedGeometryEffect(id: "island", in: ns))
                .onGeometryChange(for: CGSize.self) { $0.size } action: { if $0.height > 1 { stripSize = edge == .top ? CGSize(width: $0.height, height: $0.width) : $0 } }
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(Self.morph) { dock.open = true } }
                .transition(.opacity)
            }
        }
        .padding(edge == .top ? .horizontal : .vertical, DockModel.fillet)
        .offset(dock.snap)
        .onHover { inside in
            closeWork?.cancel()
            guard !inside, dock.open else { return }
            let work = DispatchWorkItem { withAnimation(Self.morph) { dock.open = false } }
            closeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .coordinateSpace(name: "mini")
    }

    private func island(_ edge: DockEdge, radius: CGFloat, fillet: CGFloat) -> some View {
        let shape = IslandShape(edge: edge, fillet: fillet, edgeRadius: dock.settled ? 0 : 26, radius: radius)
        return ZStack {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(colors: [.black.opacity(0.92), Color(white: 0.06).opacity(0.72)], startPoint: .top, endPoint: .bottom)
        }
        .clipShape(shape)
        .padding(edge == .top ? .horizontal : .vertical, -fillet)
    }

    // MARK: 刘海

    private var topStripView: some View {
        HStack(spacing: 8) {
            ForEach(groups.prefix(6)) { GroupRing(group: $0) }
        }
        .padding(.horizontal, 8)
        .frame(height: DockModel.stripWidth)
    }

    @State private var listSize: CGSize = .zero
    @State private var stripSize: CGSize = .zero

    /// 窗口宽度固定 = 列表 + 子栏（子栏不显示时那块是透明的），弹出子栏不用改宽度，内容不会跳；
    /// 竖条模式下要放得下展开后的列表；高度再放得下子栏（只往下长，右上角不动）
    private var windowSize: CGSize {
        if let edge = dock.edge {
            let list = CGSize(width: max(listSize.width, 268), height: max(listSize.height, 120))
            if edge == .top {
                return CGSize(width: max(list.width, stripSize.height) + 2 * DockModel.fillet, height: max(list.height, stripSize.width))
            }
            return CGSize(width: list.width, height: max(list.height, stripSize.height) + 2 * DockModel.fillet)
        }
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
                    if dock.edge != nil { dock.undock?(); return }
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

// MARK: - 拖动窗口

/// 系统的「按住背景拖窗口」碰到带点击手势的地方（贴边的岛、平台行）就不起作用了，窗口会像卡住一样。
/// 这里自己接：按下后移动超过 3pt 就交给系统拖窗口；没移动就是普通点击，点击手势照常触发。
private struct WindowDrag: ViewModifier {
    @State private var started = false
    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { _ in
                    guard !started, let event = NSApp.currentEvent, let window = event.window else { return }
                    started = true
                    window.performDrag(with: event)   // 一直到松手才返回
                    DispatchQueue.main.async { started = false }
                }
                .onEnded { _ in started = false }
        )
    }
}

// MARK: - 贴边（灵动岛）

enum DockEdge: String { case left, right, top }

@MainActor
final class DockModel: ObservableObject {
    static let fillet: CGFloat = 20
    static let stripWidth: CGFloat = 52
    /// 贴在哪条边；nil = 普通浮窗
    @Published var edge: DockEdge? {
        didSet { UserDefaults.standard.set(edge?.rawValue ?? "", forKey: "floatingDock") }
    }
    /// 贴边时是否点开成了列表
    @Published var open = false
    /// 吸附动画：内容先停在松手的位置，再弹到边上
    @Published var snap: CGSize = .zero
    /// false = 还没贴稳：贴边那侧还是圆角、没有内凹圆角
    @Published var settled = true
    /// 竖条的长度，用来判断拖到了哪里
    var stripLength: CGFloat = 0
    var undock: (() -> Void)?

    init() { edge = DockEdge(rawValue: UserDefaults.standard.string(forKey: "floatingDock") ?? "") }
}

/// 岛的形状：先按「贴右边」画，再翻转 / 旋转到实际的边。
/// rect 在贴边方向的两端各多出 fillet，用来画和屏幕边相接的内凹圆角；岛身和圆角是同一个路径，不会有接缝。
struct IslandShape: Shape {
    var edge: DockEdge
    var fillet: CGFloat
    var edgeRadius: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(fillet, AnimatablePair(edgeRadius, radius)) }
        set { fillet = newValue.first; edgeRadius = newValue.second.first; radius = newValue.second.second }
    }

    func path(in rect: CGRect) -> Path {
        let vertical = edge != .top
        let w = vertical ? rect.width : rect.height
        let h = vertical ? rect.height : rect.width
        let f = max(0, min(fillet, h / 4))
        let body = CGRect(x: 0, y: f, width: w, height: max(0, h - 2 * f))
        let r = min(radius, body.width / 2, body.height / 2)
        let er = min(edgeRadius, body.width / 2, body.height / 2)
        var p = UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: r,
                                       bottomTrailingRadius: er, topTrailingRadius: er).path(in: body)
        if f > 0.5 {
            var t = Path()
            t.move(to: CGPoint(x: w, y: 0))
            t.addArc(tangent1End: CGPoint(x: w, y: f), tangent2End: CGPoint(x: 0, y: f), radius: f)
            t.addLine(to: CGPoint(x: w, y: f))
            t.closeSubpath()
            var b = Path()
            b.move(to: CGPoint(x: w, y: h))
            b.addArc(tangent1End: CGPoint(x: w, y: h - f), tangent2End: CGPoint(x: 0, y: h - f), radius: f)
            b.addLine(to: CGPoint(x: w, y: h - f))
            b.closeSubpath()
            p.addPath(t)
            p.addPath(b)
        }
        let transform: CGAffineTransform
        switch edge {
        case .right: transform = .identity
        case .left: transform = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)
        case .top: transform = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: w)   // 右边 → 上边
        }
        return p.applying(transform).offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

private struct Glass: View {
    let radius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(.ultraThinMaterial)
            .overlay(RoundedRectangle(cornerRadius: radius).fill(LinearGradient(colors: [.black.opacity(0.92), Color(white: 0.06).opacity(0.6)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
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
        .padding(.horizontal, 8).padding(.top, 7).padding(.bottom, 9)
        .background { background }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
        .onTapGesture { TerminalLauncher.activate(session.terminal) }
        .help("\(session.agentName) · \(session.project)")
    }

    @ViewBuilder private var background: some View {
        switch session.status {
        case .waiting: Color.white.opacity(0.07)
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
        .padding(.horizontal, 8).padding(.top, 7).padding(.bottom, 9)
        .background { background }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay {
            if group.waitingCount > 0 {
                RoundedRectangle(cornerRadius: 9).strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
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
            Color.white.opacity(0.07)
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
