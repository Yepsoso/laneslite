#if os(macOS)
import AppKit
import StripCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBar: MenuBarController!
    private var controller: StripController?
    private var tooltipReclaimer: TooltipReclaimer?
    private let permission = AccessibilityPermission()

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarController()
        menuBar.onQuit = { NSApp.terminate(nil) }
        // 菜单栏图标的 tooltip 偶尔会变成孤儿浮窗卡在屏幕中间，跟着这个守卫收掉。
        tooltipReclaimer = TooltipReclaimer(statusItem: menuBar.statusItem)
        tooltipReclaimer?.start()
        suppressOwnWindows()
        // 自己的窗若稍后才出现，会变成 Key/Main，这里再拦一次。
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let window = note.object as? NSWindow else { return }
                self?.suppress(window)
            }
        }
        DispatchQueue.main.async { [weak self] in self?.suppressOwnWindows() }

        // 1) 先过权限关：没授权就引导，授权后自动继续（无需重启 App）。
        if permission.isTrusted {
            start()
        } else {
            menuBar.showNeedsPermission()
            permission.requestAndWait { [weak self] in self?.start() }
        }
    }

    private func start() {
        // 2) 冲突提示：台前调度 / 其他窗口管理器。只提示，不阻止。
        let warnings = ConflictChecker.currentWarnings()
        if !warnings.isEmpty { menuBar.showWarnings(warnings) }

        let c = StripController()
        c.onStateChange = { [weak self] state in
            self?.menuBar.update(state)
        }
        menuBar.onTogglePause = { [weak c] in c?.togglePause() }
        menuBar.onSetMode = { [weak c] mode in c?.setMode(mode) }
        menuBar.onSetCenteredWidth = { [weak c] width in c?.setCenteredWidth(width) }
        menuBar.onSetRule = { [weak c] bundleID, rule in c?.setRule(rule, for: bundleID) }
        menuBar.onSetPairWidth = { [weak c] side, width in c?.setPairWidth(width, for: side) }
        menuBar.onRetile = { [weak c] in c?.retileAll() }
        c.onModesChange = { [weak self] modes in
            self?.menuBar.updateModes(modes, nameFor: { [weak c] bundleID in
                c?.displayName(for: bundleID) ?? bundleID
            })
        }
        menuBar.tileCandidates = { [weak c] in c?.tileCandidates() ?? [] }
        menuBar.onSelectTile = { [weak c] id, slot in c?.selectTile(id, slot: slot) }
        controller = c
        c.start()
        // 启动后先把当前模式显示出来。
        menuBar.updateModes(c.modes, nameFor: { [weak c] bundleID in
            c?.displayName(for: bundleID) ?? bundleID
        })
    }

    /// 菜单栏 App 不该有自己的普通窗口。万一出现标题带 Lanes 的窗（会停在屏幕正中），立刻藏掉。
    /// 不碰状态栏和菜单弹出层，免得把菜单栏图标一起关了。
    private func suppressOwnWindows() {
        NSApp.windows.forEach { suppress($0) }
    }

    private func suppress(_ window: NSWindow) {
        // 只关普通/浮层窗口：状态栏和弹出菜单在更高的 window level，不会被碰到。
        guard window.level == .normal || window.level == .floating else { return }
        let title = window.title
        let ours = title.localizedCaseInsensitiveContains("lane")
            || (window.styleMask.contains(.titled) && title.isEmpty)
        guard ours else { return }
        window.orderOut(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        // “干净退出”：把所有窗口放回接管前的位置，避免窗口卡在屏外。
        controller?.restoreOriginalFrames()
    }
}
#endif
