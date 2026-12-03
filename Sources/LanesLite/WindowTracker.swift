#if os(macOS)
import AppKit
import ApplicationServices

/// 监听窗口生命周期与焦点：每个普通 App 一个 AXObserver + NSWorkspace 通知。
final class WindowTracker {
    enum Event {
        case created(AXWindow)
        case destroyed(AXUIElement)
        case minimized(AXUIElement)
        case deminimized(AXWindow)
        case focused(AXWindow)
        case titleChanged
        case appTerminated(pid_t)
        /// 整个 App 被隐藏了（⌘H）。
        case appHidden(pid_t)
        /// App 重新出现了（⌘H 再按一次或点 Dock 图标）。
        case appUnhidden(pid_t)
    }

    var onEvent: ((Event) -> Void)?

    private var observers: [pid_t: AXObserver] = [:]
    private var workspaceTokens: [NSObjectProtocol] = []
    private var running = false
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    func start() {
        running = true
        for app in NSWorkspace.shared.runningApplications { observe(app) }

        let nc = NSWorkspace.shared.notificationCenter
        workspaceTokens.append(nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
                                              object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            // 刚启动的 App AX 可能还没就绪，稍等再挂观察者，并把它已有的窗口报上来。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard let self, self.running, !app.isTerminated else { return }
                self.observe(app)
                self.reportExistingWindows(of: app)
            }
        })
        workspaceTokens.append(nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                              object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.unobserve(pid: app.processIdentifier)
            self?.onEvent?(.appTerminated(app.processIdentifier))
        })
        workspaceTokens.append(nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                              object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.reportFocusedWindow(of: app.processIdentifier)
        })
        // ⌘H 隐藏 / 取消隐藏：隐藏中的 App 不能留在条带里，
        // 否则下一次重排会给它的窗口写位置，把整个 App 叫回屏幕。
        workspaceTokens.append(nc.addObserver(forName: NSWorkspace.didHideApplicationNotification,
                                              object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.onEvent?(.appHidden(app.processIdentifier))
        })
        workspaceTokens.append(nc.addObserver(forName: NSWorkspace.didUnhideApplicationNotification,
                                              object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.onEvent?(.appUnhidden(app.processIdentifier))
        })
    }

    func stop() {
        running = false
        workspaceTokens.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceTokens.removeAll()
        for pid in Array(observers.keys) { unobserve(pid: pid) }
    }

    /// 当前所有 App 的所有窗口（启动时收编用）。
    func allWindows() -> [AXWindow] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != ownPID }
            .flatMap { windows(of: $0.processIdentifier) }
    }

    func windows(of pid: pid_t) -> [AXWindow] {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list.map { AXWindow(element: $0, pid: pid) }
    }

    func focusedWindow() -> AXWindow? {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ownPID else { return nil }
        return focusedWindow(of: front.processIdentifier)
    }

    /// 以当前前台 App 的焦点窗口为准，忽略已经过时的后台通知。
    func refreshFrontmostWindow() -> AXWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.activationPolicy == .regular,
              app.processIdentifier != ownPID else { return nil }
        return focusedWindow(of: app.processIdentifier)
    }

    /// 自己刚 focus() 过后补查一次，避免 AX 通知没送到导致布局不写。
    func recheckFocus(of pid: pid_t) {
        reportFocusedWindow(of: pid)
    }

    /// 给单个窗口挂“被销毁”通知（App 元素上的同名通知不会因窗口关闭而触发）。
    func watch(window: AXWindow) {
        guard let observer = observers[window.pid] else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for name in [kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification,
                     kAXWindowDeminiaturizedNotification, kAXTitleChangedNotification] {
            AXObserverAddNotification(observer, window.element, name as CFString, refcon)
        }
    }

    func unwatch(window: AXWindow) {
        guard let observer = observers[window.pid] else { return }
        // 保留恢复最小化通知，以便窗口重新入条。
        AXObserverRemoveNotification(observer, window.element, kAXUIElementDestroyedNotification as CFString)
    }

    // MARK: - 私有

    private func observe(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, pid != ownPID, observers[pid] == nil else { return }

        var observer: AXObserver?
        guard AXObserverCreate(pid, axCallback, &observer) == .success, let observer else { return }

        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification,
                  kAXWindowMiniaturizedNotification,
                  kAXWindowDeminiaturizedNotification] {
            AXObserverAddNotification(observer, appElement, n as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        observers[pid] = observer
    }

    private func unobserve(pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    private func reportExistingWindows(of app: NSRunningApplication) {
        for w in windows(of: app.processIdentifier) { onEvent?(.created(w)) }
    }

    private func reportFocusedWindow(of pid: pid_t) {
        // 后台 App 也会发自己的焦点通知；延迟到达的激活通知同样不能代表当前前台。
        guard running, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
        if let w = focusedWindow(of: pid) { onEvent?(.focused(w)) }
    }

    private func focusedWindow(of pid: pid_t) -> AXWindow? {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return AXWindow(element: (value as! AXUIElement), pid: pid)
    }

    fileprivate func handle(notification: String, element: AXUIElement) {
        guard running else { return }
        switch notification {
        case kAXTitleChangedNotification:
            onEvent?(.titleChanged)
        case kAXWindowCreatedNotification:
            // 新窗口的 subrole/尺寸有时要等一会儿才稳定。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard self?.running == true else { return }
                if let w = AXWindow(element: element) { self?.onEvent?(.created(w)) }
            }
        case kAXFocusedWindowChangedNotification:
            var pid: pid_t = 0
            if AXUIElementGetPid(element, &pid) == .success { reportFocusedWindow(of: pid) }
        case kAXUIElementDestroyedNotification:
            onEvent?(.destroyed(element))
        case kAXWindowMiniaturizedNotification:
            onEvent?(.minimized(element))
        case kAXWindowDeminiaturizedNotification:
            if let w = AXWindow(element: element) { onEvent?(.deminimized(w)) }
        default:
            break
        }
    }
}

/// AXObserver 的 C 回调，不能捕获上下文，用 refcon 取回 WindowTracker。
private func axCallback(_ observer: AXObserver, _ element: AXUIElement,
                        _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let tracker = Unmanaged<WindowTracker>.fromOpaque(refcon).takeUnretainedValue()
    tracker.handle(notification: notification as String, element: element)
}
#endif
