#if os(macOS)
import AppKit
import StripCore

/// 回收没人管的菜单栏 tooltip 浮窗。
///
/// 菜单栏图标的 tooltip 画在 NSToolTipPanel 里（window level 103，在普通窗口之上）。
/// 正常鼠标一移开就消失，但 LanesLite 用 AX 把别的 App 抢到前台时会打断 tooltip 的跟踪循环，
/// 面板就留在屏幕上，还跟着鼠标跑，点不掉——2026-11-29 记过一次「屏幕中间出现 lanes 字」。
///
/// 这里定期扫一遍：鼠标已经不在图标上、tooltip 却还挂在屏幕上，那就是孤儿，收掉。
final class TooltipReclaimer {
    private let statusItem: NSStatusItem
    private var timer: Timer?

    init(statusItem: NSStatusItem) {
        self.statusItem = statusItem
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.sweep() }
        // 用 common 模式：菜单展开时 AppKit 跑的是事件跟踪模式，默认模式下的定时器不触发。
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 收掉孤儿的 tooltip 浮窗。
    func sweep() {
        let over = mouseOverButton
        for window in NSApp.windows where Self.isTooltipPanel(window) {
            guard TooltipGuard.shouldReclaim(isVisible: window.isVisible, mouseOverButton: over) else { continue }
            window.orderOut(nil)
        }
    }

    /// 抢别的 App 前台会把 tooltip 的跟踪循环打断，面板会变成留在屏幕上的孤儿。
    /// 所以在动焦点之前先把正在显示的 tooltip 收掉。
    static func hideVisibleTooltips() {
        for window in NSApp.windows where isTooltipPanel(window) {
            window.orderOut(nil)
        }
    }

    /// NSToolTipPanel 不是公开类，只能按类名认。
    private static func isTooltipPanel(_ window: NSWindow) -> Bool {
        NSStringFromClass(type(of: window)) == "NSToolTipPanel"
    }

    /// 鼠标此刻是否压在状态栏图标上。
    private var mouseOverButton: Bool {
        guard let button = statusItem.button, let window = button.window else { return false }
        let rect = window.convertToScreen(button.convert(button.bounds, to: nil)).insetBy(dx: -4, dy: -4)
        return rect.contains(NSEvent.mouseLocation)
    }
}
#endif
