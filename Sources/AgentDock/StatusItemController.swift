import AppKit
import Combine
import SwiftUI

/// 菜单栏图标 + 点击弹出的面板。
/// 刘海屏 Mac 上，新加的菜单栏图标默认排在最左边、紧挨刘海，图标一多就被藏起来。
/// 这里给图标设一个「靠右」的首选位置，让它排到第三方图标的最右侧（靠近时钟）。
@MainActor
final class StatusItemController: NSObject {
    private static let autosaveName = "AgentDockStatusItem"

    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private var cancellable: AnyCancellable?

    var isPopoverShown: Bool { popover.isShown }

    init(store: SessionStore) {
        // 位置是「离屏幕右边缘的距离」；只在用户没手动 ⌘-拖动过时设置
        let key = "NSStatusItem Preferred Position \(Self.autosaveName)"
        if UserDefaults.standard.object(forKey: key) == nil {
            UserDefaults.standard.set(260, forKey: key)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = Self.autosaveName
        statusItem.behavior = []   // 不允许被拖出菜单栏后消失

        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.contentViewController = NSHostingController(rootView: LanguageRoot(PanelView(store: store)))
        super.init()

        if let button = statusItem.button {
            button.image = store.menuBarImage
            button.imagePosition = .imageOnly
            button.toolTip = "AgentDock"
            button.target = self
            button.action = #selector(togglePopover(_:))
        }

        cancellable = store.$menuBarImage
            .receive(on: RunLoop.main)
            .sink { [weak self] image in self?.statusItem.button?.image = image }
    }

    /// takeFocus: false 只显示不抢键盘（调试截图用，免得用户别处的按键落到「批准」上）
    func showPopover(takeFocus: Bool = true) {
        guard let button = statusItem.button, !popover.isShown else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if takeFocus { popover.contentViewController?.view.window?.makeKey() }
    }

    func closePopover() { popover.performClose(nil) }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}
