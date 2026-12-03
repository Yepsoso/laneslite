/// 与平台无关的矩形。坐标系约定与 macOS Accessibility API 一致：
/// 原点在主屏左上角，y 向下增长（AX 全局坐标）。AppKit 的 NSScreen 坐标（左下原点）
/// 由 App 层负责换算后再传进来。
public struct Rect: Equatable, CustomStringConvertible, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }

    public var description: String { "(\(x), \(y), \(width)×\(height))" }
}

/// 窗口在 StripCore 里的不透明标识。App 层负责把 AXUIElement 映射成它。
public struct WindowID: Hashable, CustomStringConvertible, Sendable {
    public let raw: Int
    public init(_ raw: Int) { self.raw = raw }
    public var description: String { "w\(raw)" }
}
