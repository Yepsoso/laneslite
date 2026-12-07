import Foundation
import Testing
@testable import StripCore

/// 最小化 / 隐藏的窗口：不参与布局、不被 raise，恢复后放回条带。
///
/// 这一组钉的是「窗口自己弹回来 / 一次弹出好几个程序」的根因：
/// 最小化和隐藏的窗口一旦留在布局里，重排就会给它们写位置、
/// 给它们 raise，于是把它们叫回屏幕。
struct WindowActivityTests {
    let main = Display(id: "main", frame: Rect(x: 0, y: 0, width: 1600, height: 1000))
    let side = Display(id: "side", frame: Rect(x: 1600, y: 0, width: 1200, height: 800))

    // MARK: - 兜底判定

    @Test func resolveReadsMinimizedAndHidden() {
        #expect(WindowActivity.resolve(isMinimized: false, appIsHidden: false) == .active)
        #expect(WindowActivity.resolve(isMinimized: true, appIsHidden: false) == .suspended(.minimized))
        #expect(WindowActivity.resolve(isMinimized: false, appIsHidden: true) == .suspended(.hidden))
        #expect(WindowActivity.resolve(isMinimized: true, appIsHidden: true) == .suspended(.minimized),
                "两个信号都在时记最小化：恢复信号会分两次到")
        #expect(WindowActivity.suspended(.hidden).isSuspended)
        #expect(WindowActivity.active.reason == nil)
    }

    /// 刚停用的一小段时间里不恢复：AX / 工作区的状态还没落定，
    /// 这会儿读到的「没最小化」是旧值，信它就把刚最小化的窗口写回屏幕。
    @Test func resumeWaitsForTheStateToSettle() {
        let now = Date()
        #expect(WindowActivity.canResume(suspendedAt: nil, now: now), "没停用过的窗口随时可以恢复")
        let justSuspended = now.addingTimeInterval(-0.05)
        #expect(!WindowActivity.canResume(suspendedAt: justSuspended, now: now), "刚停用的先别恢复")
        let longAgo = now.addingTimeInterval(-WindowActivity.resumeGracePeriod - 0.01)
        #expect(WindowActivity.canResume(suspendedAt: longAgo, now: now), "过了宽限期就可以恢复")
    }

    // MARK: - 停用

    @Test func suspendedWindowLeavesTheLayout() {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)

        d.suspend(WindowID(2), reason: .minimized)
        #expect(d.isSuspended(WindowID(2)))
        #expect(d.suspensionReason(for: WindowID(2)) == .minimized)
        #expect(d.layout().map(\.window) == [WindowID(1)], "停用的窗口不参与布局")
        #expect(d.columns(on: "main").map(\.window) == [WindowID(1)])
    }

    @Test func centeredOverlayIsSuspendedToo() {
        var d = DisplayStrips(displays: [main], mode: .centered)
        d.setPolicy(mode: .centered, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)

        d.suspend(WindowID(2), reason: .hidden)
        #expect(d.layout().map(\.window) == [WindowID(1)], "居中浮层里的窗口同样要停用")
        #expect(d.centered.count == 1)
    }

    @Test func resumePutsTheWindowBackWithItsWidth() {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", width: .fixed(400), focus: true)
        d.insert(WindowID(2), on: "main", focus: true)

        d.suspend(WindowID(1), reason: .minimized)
        let ok = d.resume(WindowID(1))
        #expect(ok)
        #expect(!d.isSuspended(WindowID(1)))
        #expect(d.layout().count == 2)
        #expect(d.strips["main"]?.columns.first { $0.window == WindowID(1) }?.width == .fixed(400),
                "恢复后沿用停用前的列宽")
    }

    @Test func resumeAfterTheScreenIsGoneLandsOnAnActiveScreen() {
        var d = DisplayStrips(displays: [main, side], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "side", focus: true)
        d.suspend(WindowID(1), reason: .hidden)

        d.updateDisplays([main])
        let ok = d.resume(WindowID(1))
        #expect(ok)
        #expect(d.displayID(for: WindowID(1)) == "main", "原来那屏没了就落到当前屏")
    }

    @Test func suspendIsIdempotent() {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", width: .fixed(400), focus: true)

        d.suspend(WindowID(1), reason: .minimized)
        d.suspend(WindowID(1), reason: .hidden)
        #expect(d.suspensionReason(for: WindowID(1)) == .minimized, "重复停用不改原因和落脚点")
        let ok = d.resume(WindowID(1))
        #expect(ok)
        #expect(d.strips["main"]?.columns.first { $0.window == WindowID(1) }?.width == .fixed(400))
    }

    @Test func forgetClearsTheSuspensionRecord() {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.suspend(WindowID(1), reason: .minimized)

        d.forget(WindowID(1))
        #expect(!d.isSuspended(WindowID(1)))
        let ok = d.resume(WindowID(1))
        #expect(!ok, "窗口已经关掉，不再恢复")
    }

    /// 放不回去的窗口不能把停用记录一起弄丢：丢了就永远回不到条带里。
    @Test func resumeKeepsTheRecordWhenTheWindowCannotBePlaced() {
        var d = DisplayStrips(displays: [], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.suspend(WindowID(1), reason: .minimized)

        let ok = d.resume(WindowID(1))
        #expect(!ok, "没有屏可放，放不回去")
        #expect(d.isSuspended(WindowID(1)), "放不回去就还是停用状态，等屏幕回来再恢复")
    }

    @Test func sessionSkipsSuspendedWindows() {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        let identities = [WindowID(1): WindowIdentity(bundleID: "app.a", title: "A"),
                         WindowID(2): WindowIdentity(bundleID: "app.b", title: "B")]

        d.suspend(WindowID(2), reason: .hidden)
        let session = Session.capture(d, identities: identities)
        #expect(session.strips.first?.columns.map(\.identity.title) == ["A"], "停用的窗口不写进会话")
    }

    // MARK: - 写入布局

    @Test func centeredLayoutUsesSystemFocusInsteadOfRememberedFocus() {
        var d = DisplayStrips(displays: [main], mode: .centered)
        d.setPolicy(mode: .centered, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.focus(WindowID(2))

        // 模型仍记着窗口 2，但用户已经点到窗口 1；包括同一个 App 的其他窗口。
        #expect(d.shouldApplyLayout(to: WindowID(1), systemFocusedWindow: WindowID(1)))
        #expect(!d.shouldApplyLayout(to: WindowID(2), systemFocusedWindow: WindowID(1)),
                "旧焦点不能让后台窗口被重新摆放")
        #expect(!d.shouldApplyLayout(to: WindowID(1), systemFocusedWindow: nil))
        #expect(!d.shouldApplyLayout(to: WindowID(2), systemFocusedWindow: nil),
                "焦点在对话框、浮动窗口或桌面时，不碰居中窗口")
    }

    @Test func suspendedWindowIsNeverWrittenEvenIfFocusIsStale() {
        var d = DisplayStrips(displays: [main], mode: .centered)
        d.setPolicy(mode: .centered, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.focus(WindowID(2))

        d.suspend(WindowID(2), reason: .minimized)
        #expect(!d.shouldApplyLayout(to: WindowID(2), systemFocusedWindow: WindowID(2)),
                "最小化的窗口不能写位置")
    }

    @Test func tilingStillMovesStripWindowsButLeavesBackgroundOverlaysAlone() {
        let bundles = [WindowID(1): "app.safari", WindowID(2): "app.notes"]
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: ["app.safari": .centered], bundles: bundles)
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.focus(WindowID(1))

        #expect(d.focusedCentered == WindowID(1))
        #expect(!d.shouldApplyLayout(to: WindowID(1), systemFocusedWindow: WindowID(2)),
                "系统焦点已经在条带上时，不碰旧的居中浮层")
        #expect(d.shouldApplyLayout(to: WindowID(2), systemFocusedWindow: WindowID(2)))
        #expect(d.shouldApplyLayout(to: WindowID(2), systemFocusedWindow: WindowID(1)),
                "平铺窗口仍需要一起滚动")
        #expect(d.shouldApplyLayout(to: WindowID(1), systemFocusedWindow: WindowID(1)))
        d.suspend(WindowID(2), reason: .hidden)
        #expect(!d.shouldApplyLayout(to: WindowID(2), systemFocusedWindow: WindowID(1)))
        #expect(!d.shouldApplyLayout(to: WindowID(99), systemFocusedWindow: WindowID(99)),
                "未接管的窗口不能写位置")
    }
}
