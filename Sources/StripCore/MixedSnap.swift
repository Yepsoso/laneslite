/// 混合模式下手拖摆放的三个落点。
public enum MixedSlot: String, CaseIterable, Sendable {
    /// 双窗的左槽：贴所在屏的左边。
    case left
    /// 居中浮层：摆在屏幕正中。
    case center
    /// 双窗的右槽：贴所在屏的右边。
    case right
}

/// 一个吸附结果：落点 + 宽度档位。
public struct MixedPlacement: Equatable, Sendable {
    public var slot: MixedSlot
    public var width: CenteredWidth

    public init(slot: MixedSlot, width: CenteredWidth) {
        self.slot = slot
        self.width = width
    }
}

/// 混合模式的预设摆放：双窗左 / 居中 / 双窗右，各配窄 / 中 / 宽。
///
/// 混合模式下窗口的位置是有限的几个预设，用户手动拖动窗口时不必再去菜单里
/// 一档一档地挑。这里把拖完的位置换算成最接近的那个预设，
/// 让窗口直接落到那个位置上。
///
/// 选落点看的是「贴在哪边」：左槽比窗口左边缘离屏左多远，
/// 右槽比窗口右边缘离屏右多远，居中比窗口中点离屏中多远，三者取最近的。
/// 宽度档位独立选：比当前宽度最接近哪一档。
public enum MixedSnap {
    /// 拖完的窗口该落到哪个落点。
    public static func slot(for frame: Rect, in viewport: Rect) -> MixedSlot {
        let left = abs(frame.minX - viewport.minX)
        let right = abs(frame.maxX - viewport.maxX)
        let center = abs(frame.midX - viewport.midX)
        // 距离相同时留给居中：整屏铺满的窗口哪边都不像，就当它要居中。
        var best: MixedSlot = .center
        var bestCost = center
        if left < bestCost { best = .left; bestCost = left }
        if right < bestCost { best = .right; bestCost = right }
        return best
    }

    /// 该落点用哪一档宽度：比当前宽度最接近的一档。
    public static func width(for frame: Rect, slot: MixedSlot, in viewport: Rect) -> CenteredWidth {
        var best: CenteredWidth = .narrow
        var bestCost = abs(frame.width - targetWidth(.narrow, slot: slot, in: viewport))
        for candidate in [CenteredWidth.medium, .wide] {
            let cost = abs(frame.width - targetWidth(candidate, slot: slot, in: viewport))
            if cost < bestCost { best = candidate; bestCost = cost }
        }
        return best
    }

    /// 某个落点某一档的目标宽度。
    public static func targetWidth(_ width: CenteredWidth, slot: MixedSlot, in viewport: Rect) -> Double {
        switch slot {
        case .left, .right: return max(0, viewport.width * width.pairRatio)
        case .center: return max(0, viewport.width * width.ratio)
        }
    }

    /// 某个落点某一档的目标位置（AX 坐标）。
    public static func frame(_ width: CenteredWidth, slot: MixedSlot, in viewport: Rect) -> Rect {
        let w = targetWidth(width, slot: slot, in: viewport)
        switch slot {
        case .left:
            return Rect(x: viewport.minX, y: viewport.y, width: w, height: max(0, viewport.height))
        case .right:
            return Rect(x: viewport.maxX - w, y: viewport.y, width: w, height: max(0, viewport.height))
        case .center:
            return centeredFrame(in: viewport, width: width)
        }
    }

    /// 拖完之后取最相近的那个预设。
    public static func nearest(to frame: Rect, in viewport: Rect) -> MixedPlacement? {
        guard viewport.width > 0, viewport.height > 0, frame.width > 0 else { return nil }
        let slot = slot(for: frame, in: viewport)
        return MixedPlacement(slot: slot, width: width(for: frame, slot: slot, in: viewport))
    }

    /// 找出用户拖动的那个窗口：位置或大小变化最大的那个。
    ///
    /// 用按下和松开时的两份位置快照来比，而不是跟「上次写回的位置」比——
    /// 有些 App 有最小尺寸限制，写回去的宽度会被它顶大，拿那个当基准会误判。
    /// 变化小于 `threshold` 的当作没拖动（只是点了一下）。
    public static func draggedWindow(baseline: [WindowID: Rect], current: [WindowID: Rect],
                                     threshold: Double = 3) -> (window: WindowID, frame: Rect)? {
        var best: (window: WindowID, frame: Rect)?
        var bestDelta = 0.0
        for (id, now) in current {
            guard let before = baseline[id] else { continue }
            let delta = max(abs(now.minX - before.minX), abs(now.minY - before.minY),
                            abs(now.width - before.width), abs(now.height - before.height))
            if delta > bestDelta { bestDelta = delta; best = (id, now) }
        }
        guard bestDelta > threshold, let best else { return nil }
        return best
    }
}
