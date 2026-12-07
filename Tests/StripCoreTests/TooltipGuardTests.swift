import Testing
@testable import StripCore

/// 菜单栏 tooltip 变成孤儿浮窗的判定。
///
/// 2026-11-29 记过一次「屏幕中间出现 lanes 字」，2026-12-07 复现：屏幕正中浮着一个
/// 点不掉的灰底「LanesLite」标签——那是菜单栏图标的 tooltip 面板（NSToolTipPanel），
/// 跟鼠标跑到屏幕中间后再也没被 AppKit 收走。
/// 判定规则很简单：tooltip 还挂在屏幕上，但鼠标已经不在图标上了，就是孤儿。
struct TooltipGuardTests {
    @Test func visibleTooltipUnderCursorIsKept() {
        #expect(!TooltipGuard.shouldReclaim(isVisible: true, mouseOverButton: true),
                "鼠标还压在图标上：这是正常显示的 tooltip，不能收")
    }

    @Test func visibleTooltipAwayFromCursorIsReclaimed() {
        #expect(TooltipGuard.shouldReclaim(isVisible: true, mouseOverButton: false),
                "鼠标不在图标上：孤儿浮窗，收掉")
    }

    @Test func hiddenTooltipIsIgnored() {
        #expect(!TooltipGuard.shouldReclaim(isVisible: false, mouseOverButton: false),
                "已经看不见了，不用管")
    }
}
