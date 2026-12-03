/// 固定左右槽位：焦点只改变替换目标，不改变另一个槽位。
public struct TilePair: Sendable {
    public private(set) var slots: [WindowID?] = [nil, nil]
    public private(set) var selected = 0
    public init() {}
    public mutating func assign(_ window: WindowID, to slot: Int) {
        guard slots.indices.contains(slot) else { return }
        if let previous = slots.firstIndex(of: window), previous != slot {
            slots[previous] = slots[slot]
        }
        slots[slot] = window
        selected = slot
    }
    /// 实际仍贴合槽位的窗口才占位；局部覆盖、隐藏或移走的窗口不占位。
    public mutating func reconcile(frames: [WindowID: Rect], viewport: Rect) {
        let targets = Self.frames(in: viewport)
        for slot in slots.indices {
            guard let id = slots[slot] else { continue }
            guard let frame = frames[id], Self.matches(frame, targets[slot]) else {
                slots[slot] = nil
                continue
            }
        }
    }

    public static func frames(in viewport: Rect) -> [Rect] {
        let gap = 8.0
        let width = (viewport.width - gap) / 2
        return (0...1).map { slot in
            Rect(x: viewport.x + Double(slot) * (width + gap), y: viewport.y,
                 width: width, height: viewport.height)
        }
    }

    /// 容许 AX 写回的少量取整误差，而不是按「有相交」判断占位。
    public static func matches(_ frame: Rect, _ target: Rect) -> Bool {
        let tolerance = 12.0
        return abs(frame.x - target.x) <= tolerance
            && abs(frame.y - target.y) <= tolerance
            && abs(frame.width - target.width) <= tolerance
            && abs(frame.height - target.height) <= tolerance
    }

    public mutating func focus(_ window: WindowID) {
        if let slot = slots.firstIndex(of: window) { selected = slot }
        else {
            let target = slots.firstIndex(of: nil) ?? selected
            slots[target] = window
            selected = target
        }
    }
    public mutating func remove(_ window: WindowID) {
        for slot in slots.indices where slots[slot] == window { slots[slot] = nil }
    }

    public var isEmpty: Bool { slots.allSatisfy { $0 == nil } }
}
