#if os(macOS)
import AppKit
import ApplicationServices

/// 对一个 AXUIElement 窗口的薄封装。全部是公开 API（ApplicationServices / HIServices）。
struct AXWindow {
    let element: AXUIElement
    let pid: pid_t

    init(element: AXUIElement, pid: pid_t) {
        self.element = element
        self.pid = pid
    }

    init?(element: AXUIElement) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return nil }
        self.init(element: element, pid: pid)
    }

    func same(as other: AXUIElement) -> Bool { CFEqual(element, other) }

    // MARK: 属性

    func attribute<T>(_ name: String, as: T.Type = T.self) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    var role: String? { attribute(kAXRoleAttribute) }
    var subrole: String? { attribute(kAXSubroleAttribute) }
    var title: String? { attribute(kAXTitleAttribute) }
    var isMinimized: Bool { attribute(kAXMinimizedAttribute, as: Bool.self) ?? false }
    var isFullScreen: Bool { attribute("AXFullScreen", as: Bool.self) ?? false }

    /// 所属 App 是否被隐藏（⌘H）。
    ///
    /// 隐藏中的 App 不能参与平铺：给它的窗口写位置会让整个 App 重新出现。
    var appIsHidden: Bool {
        NSRunningApplication(processIdentifier: pid)?.isHidden ?? false
    }

    /// 有没有“全屏”绿色按钮。AeroSpace 用它作为“是不是对话框”的启发式：没有就当对话框浮动。
    var hasFullScreenButton: Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXFullScreenButtonAttribute as CFString, &value) == .success
            && value != nil
    }

    var position: CGPoint? {
        guard let v: AXValue = axValue(kAXPositionAttribute) else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v, .cgPoint, &p) ? p : nil
    }

    var size: CGSize? {
        guard let v: AXValue = axValue(kAXSizeAttribute) else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v, .cgSize, &s) ? s : nil
    }

    var frame: CGRect? {
        guard let p = position, let s = size else { return nil }
        return CGRect(origin: p, size: s)
    }

    /// 只有 AX 明确说窗口已失效才移除，短暂无响应的窗口留待重试。
    var isInvalid: Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .invalidUIElement
    }

    private func axValue(_ name: String) -> AXValue? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue)
    }

    // MARK: 写入

    @discardableResult
    func setPosition(_ point: CGPoint) -> Bool {
        var p = point
        guard let v = AXValueCreate(.cgPoint, &p) else { return false }
        return AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, v) == .success
    }

    @discardableResult
    func setSize(_ size: CGSize) -> Bool {
        var s = size
        guard let v = AXValueCreate(.cgSize, &s) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, v) == .success
    }

    /// 先缩放→再移动→再缩放（Rectangle 等工具的常见顺序）：
    /// 防止窗口在新位置时因越过屏幕边缘被系统夹住尺寸。
    @discardableResult
    func setFrame(_ rect: CGRect) -> Bool {
        var succeeded = false
        withEnhancedUIDisabled {
            _ = setSize(rect.size)
            let moved = setPosition(rect.origin)
            let resized = setSize(rect.size)
            // 最后再定位：某些 App 缩放后会自行把窗口拉回屏内。
            succeeded = setPosition(rect.origin) && moved && resized
        }
        return succeeded
    }

    /// 以实时位置为准，允许窗口位置和尺寸的小幅取整。
    func applyFrame(_ target: CGRect) -> Bool {
        if let actual = frame,
           abs(actual.minX - target.minX) <= 1, abs(actual.minY - target.minY) <= 1,
           abs(actual.width - target.width) <= 1, abs(actual.height - target.height) <= 1 {
            return true
        }
        return setFrame(target)
    }

    /// 让该窗口成为键盘焦点：raise + main，再激活所属 App。
    func focus() {
        // 抢前台会打断菜单栏 tooltip 的跟踪循环，让它变成留在屏幕上的孤儿浮窗。
        TooltipReclaimer.hideVisibleTooltips()
        // macOS 14 起 NSRunningApplication.activate 变成“协作式”，不一定能抢到前台；
        // 所以同时用 AX 把 App 设为 frontmost（同样是公开 API）。
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    }

    /// AXEnhancedUserInterface 为 true 时（常被屏幕阅读器/辅助工具打开，Chrome 等会响应），
    /// 通过 AX 移动/缩放会带动画，连续设置会互相打断导致尺寸错。
    /// 常见做法（Rectangle issue #912 / PR #285）：临时关掉，操作完再恢复。
    private func withEnhancedUIDisabled(_ body: () -> Void) {
        let app = AXUIElementCreateApplication(pid)
        let key = "AXEnhancedUserInterface" as CFString
        var value: CFTypeRef?
        let wasOn = AXUIElementCopyAttributeValue(app, key, &value) == .success && (value as? Bool) == true
        let changed = wasOn && AXUIElementSetAttributeValue(app, key, kCFBooleanFalse) == .success
        defer {
            if changed { AXUIElementSetAttributeValue(app, key, kCFBooleanTrue) }
        }
        body()
    }

    /// M0 的“要不要铺进条带”规则。
    var isTileable: Bool { canTile() }

    /// 能不能铺进条带。
    ///
    /// - Parameter ignoringMinimized: 取消最小化刚发生时，AX 的 isMinimized 可能还没更新，
    ///   这时不该拿它当门槛——否则窗口会一直卡在条带外面。
    func canTile(ignoringMinimized: Bool = false) -> Bool {
        guard pid != ProcessInfo.processInfo.processIdentifier else { return false }
        guard role == (kAXWindowRole as String) else { return false }
        guard subrole == (kAXStandardWindowSubrole as String) else { return false }  // 排除对话框/面板/浮窗
        if !ignoringMinimized, isMinimized { return false }
        guard !isFullScreen else { return false }
        guard !appIsHidden else { return false }                                     // 隐藏的 App 不进条
        guard hasFullScreenButton else { return false }                              // 固定尺寸窗口当对话框
        guard let s = size, s.width >= 100, s.height >= 100 else { return false }
        return true
    }
}
#endif
