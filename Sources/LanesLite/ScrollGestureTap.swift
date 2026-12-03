#if os(macOS)
import AppKit
import CoreGraphics

/// ⌃⌥ + 两指横扫 / 滚轮 → 滚动条带。
/// 用“主动”CGEventTap（.defaultTap）才能吞掉这次滚动、不让底下的 App 也滚；
/// 主动 tap 走的是“辅助功能”授权（被动 .listenOnly 走“输入监控”）——我们本来就有辅助功能权限。
final class ScrollGestureTap {
    /// dx：条带要平移的点数（正 = 视口向右）。
    var onScroll: ((Double) -> Void)?
    /// 手指离开 / 滚动停止后回调一次，用来吸附到最近的列。
    var onScrollEnd: (() -> Void)?
    /// 方向：不同的“自然滚动”设置手感相反，在 Mac 上实测后可调。
    var invert = false

    fileprivate var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var endTimer: Timer?

    @discardableResult
    func start() -> Bool {
        let mask = CGEventMask(1) << CGEventMask(CGEventType.scrollWheel.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: scrollTapCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            NSLog("LanesLite: 无法创建滚动事件 tap（检查辅助功能权限）")
            return false
        }
        self.port = port
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func stop() {
        endTimer?.invalidate()
        if let port { CGEvent.tapEnable(tap: port, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        port = nil; source = nil
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }   // 系统超时会自动停用 tap，要重新打开
            return Unmanaged.passUnretained(event)
        }
        guard type == .scrollWheel else { return Unmanaged.passUnretained(event) }

        let flags = event.flags
        guard flags.contains(.maskControl), flags.contains(.maskAlternate) else {
            return Unmanaged.passUnretained(event)          // 没按 ⌃⌥：交还给 App 正常滚动
        }

        let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let horizontal = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
        let vertical = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        // 触控板用横向分量；普通鼠标滚轮只有纵向，把它当横向用。
        var dx = continuous ? -horizontal : -vertical * 4
        if abs(dx) < 0.01, continuous { dx = -vertical }
        if invert { dx = -dx }

        if dx != 0 { onScroll?(dx) }
        scheduleEnd()
        return nil                                           // 吞掉这次滚动
    }

    private func scheduleEnd() {
        endTimer?.invalidate()
        endTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
            self?.onScrollEnd?()
        }
    }
}

private func scrollTapCallback(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent,
                               _ refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<ScrollGestureTap>.fromOpaque(refcon).takeUnretainedValue()
    return tap.handle(type: type, event: event)
}
#endif
