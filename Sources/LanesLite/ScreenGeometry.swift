#if os(macOS)
import AppKit
import StripCore

/// NSScreen（左下原点、y 向上）↔ AX 全局坐标（主屏左上原点、y 向下）的换算。
enum ScreenGeometry {
    /// 主屏 = NSScreen.screens[0]（带菜单栏的那块），AX 坐标以它的左上角为原点。
    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// 某屏的可用区域（扣掉菜单栏和 Dock），转成 AX 坐标的 Rect。
    static func axVisibleRect(of screen: NSScreen) -> Rect {
        let vf = screen.visibleFrame
        return Rect(x: Double(vf.minX),
                    y: Double(primaryHeight - vf.maxY),
                    width: Double(vf.width),
                    height: Double(vf.height))
    }

    static var displays: [Display] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let id = CGDisplayCreateUUIDFromDisplayID(number.uint32Value).takeRetainedValue()
            let frame = screen.frame
            return Display(id: CFUUIDCreateString(nil, id) as String,
                           frame: Rect(x: frame.minX, y: primaryHeight - frame.maxY,
                                       width: frame.width, height: frame.height),
                           viewport: axVisibleRect(of: screen))
        }
    }
}

extension Rect {
    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
#endif
