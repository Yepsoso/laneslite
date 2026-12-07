import Foundation

/// 状态栏 tooltip 孤儿浮窗的回收规则。
///
/// 菜单栏图标的 tooltip（"LanesLite"）由 macOS 画在 NSToolTipPanel 里，
/// window level 是 103（在普通窗口之上）。正常情况下鼠标一移开就消失，
/// 但 LanesLite 会用 AX 把别的 App 抢到前台，这个动作会打断 tooltip 的跟踪循环，
/// 面板就留在屏幕上跟着鼠标跑，点不掉——2026-11-29 记过一次「屏幕中间出现 lanes 字」。
///
/// 判定：tooltip 浮窗还可见，但鼠标已经不在状态栏图标上。正常 tooltip 只在悬停时存在，
/// 所以这种就是没人管的孤儿，直接收掉。
public enum TooltipGuard {
    /// 该不该收掉这个 tooltip 浮窗。
    ///
    /// - Parameters:
    ///   - isVisible: 浮窗当前是否可见（不在屏幕上就不用管）。
    ///   - mouseOverButton: 鼠标此刻是否压在状态栏图标上。
    public static func shouldReclaim(isVisible: Bool, mouseOverButton: Bool) -> Bool {
        isVisible && !mouseOverButton
    }
}
