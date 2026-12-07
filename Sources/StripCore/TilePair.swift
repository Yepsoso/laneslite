import Foundation

/// 固定左右两个槽位的双窗。
///
/// 左槽贴所在屏幕的左边、右槽贴所在屏幕的右边，两侧各记各的宽度档位（窄 1/3、中 1/2、宽 2/3 屏宽）。
/// 两侧在不同屏幕时各按自己那块屏算宽度；同一块屏上两窗加起来放不下，就按比例缩到刚好放得下。
/// 焦点只改变“替换哪一侧”，不会把另一侧的窗口挤走。
public struct TilePair: Sendable {
    /// 左右两个槽位装的窗口，空槽是 nil。
    public private(set) var slots: [WindowID?] = [nil, nil]
    /// 每个槽位各自的宽度档位，相对所在屏幕的可用宽度。
    public private(set) var widths: [CenteredWidth] = [.defaultWidth, .defaultWidth]
    /// 每个槽位所在屏幕的 ID；空槽是 nil。
    public private(set) var displayIDs: [String?] = [nil, nil]
    /// 当前选中的槽位：下一次替换动的是它。
    public private(set) var selected = 0

    public init() {}

    /// 把窗口放进某个槽位。窗口已经在另一侧时先对调，不产生重复。
    public mutating func assign(_ window: WindowID, to slot: Int,
                                width: CenteredWidth = .defaultWidth, displayID: String? = nil) {
        guard slots.indices.contains(slot) else { return }
        if let previous = slots.firstIndex(of: window), previous != slot {
            slots[previous] = slots[slot]
            widths[previous] = widths[slot]
            displayIDs[previous] = displayIDs[slot]
        }
        slots[slot] = window
        widths[slot] = width
        displayIDs[slot] = displayID ?? displayIDs[slot]
        selected = slot
    }

    /// 改某一侧的宽度档位；空槽不记（等窗口进来时再用这一档）。
    public mutating func setWidth(_ width: CenteredWidth, for slot: Int) {
        guard slots.indices.contains(slot), slots[slot] != nil else { return }
        widths[slot] = width
    }

    /// 清空某一侧。
    public mutating func clear(_ slot: Int) {
        guard slots.indices.contains(slot) else { return }
        slots[slot] = nil
    }

    /// 两窗的目标位置：左槽贴左边缘，右槽贴右边缘。
    /// - Parameter viewports: 左、右两侧各自所在屏幕的可用区；只给一个时两侧共用。
    public func frames(in viewports: [Rect], gap: Double = 0) -> [Rect] {
        guard let leftViewport = viewports.first else { return [] }
        let rightViewport = viewports.count > 1 ? viewports[1] : leftViewport
        var left = max(0, leftViewport.width * widths[0].pairRatio)
        var right = max(0, rightViewport.width * widths[1].pairRatio)
        // 同一块屏上、两侧都有窗口时，加起来放不下就按比例缩到刚好放得下，中间留出 gap。
        if leftViewport == rightViewport, slots[0] != nil, slots[1] != nil {
            let available = max(0, leftViewport.width - gap)
            let total = left + right
            if total > available, total > 0 {
                let scale = available / total
                left *= scale
                right *= scale
            }
        }
        return [
            Rect(x: leftViewport.x, y: leftViewport.y, width: left, height: leftViewport.height),
            Rect(x: rightViewport.maxX - right, y: rightViewport.y, width: right, height: rightViewport.height)
        ]
    }

    /// 两侧在同一块屏上的目标位置。
    public func frames(in viewport: Rect, gap: Double = 0) -> [Rect] {
        frames(in: [viewport, viewport], gap: gap)
    }

    /// 实际还贴合槽位的窗口才占位；被挪走、隐藏、变全屏的窗口腾出位置。
    /// - Parameter targets: 槽位当前的目标位置（宽度改过之后要用新目标比对）。
    public mutating func reconcile(current: [WindowID: Rect], targets: [Rect]) {
        for slot in slots.indices {
            guard let id = slots[slot], slot < targets.count else { continue }
            guard let frame = current[id], covers(frame, targets[slot]) else {
                slots[slot] = nil
                continue
            }
        }
    }

    /// 窗口还基本待在槽位里才算占位（盖住目标区域的一半以上）。
    /// 用面积比而不是逐边比对：宽度档位一换，目标就变了，逐边比会把窗口误判成“被挪走了”。
    private func covers(_ frame: Rect, _ target: Rect) -> Bool {
        guard target.width > 0, target.height > 0 else { return false }
        let width = max(0, min(frame.maxX, target.maxX) - max(frame.minX, target.minX))
        let height = max(0, min(frame.maxY, target.maxY) - max(frame.minY, target.minY))
        return width * height >= target.width * target.height * 0.5
    }

    /// 容许 AX 写回的少量取整误差，而不是按「有相交」判断占位。
    public static func matches(_ frame: Rect, _ target: Rect) -> Bool {
        let tolerance = 12.0
        return abs(frame.x - target.x) <= tolerance
            && abs(frame.y - target.y) <= tolerance
            && abs(frame.width - target.width) <= tolerance
            && abs(frame.height - target.height) <= tolerance
    }

    /// 把焦点交给某个窗口：它已经在槽里就选中该槽，空着的另一侧先被填上。
    public mutating func focus(_ window: WindowID) {
        if let slot = slots.firstIndex(of: window) { selected = slot }
        else {
            let target = slots.firstIndex(of: nil) ?? selected
            slots[target] = window
            selected = target
        }
    }

    /// 窗口没了就腾出它的槽位。
    public mutating func remove(_ window: WindowID) {
        for slot in slots.indices where slots[slot] == window {
            slots[slot] = nil
            displayIDs[slot] = nil
        }
    }

    public var isEmpty: Bool { slots.allSatisfy { $0 == nil } }
}
