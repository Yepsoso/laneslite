/// 一个窗口在屏幕上的目标摆放。
public struct Placement: Equatable, Sendable {
    public enum Visibility: Equatable, Sendable {
        /// 完全在视口内。
        case visible
        /// 一部分在视口内（照常摆放，超出部分在屏幕外/被裁）。
        case partial
        /// 完全在视口外：停靠在左/右边缘只露一条细边。
        case parkedLeft
        case parkedRight
    }

    public var window: WindowID
    public var frame: Rect
    public var visibility: Visibility
    public var isFocused: Bool
}

extension Strip {
    /// 根据当前视口偏移计算每个窗口的屏幕坐标（AX 坐标系）。
    /// App 层只需要把 frame 逐个写回 AX，并跳过与上次相同的 frame。
    /// - Parameter offset: 指定视口偏移（动画中间帧用）；nil 表示用当前 viewOffset。
    /// - Parameter centeredWidth: 单窗口居中时用的宽度档位（按那个窗口所属 App 的设置）。
    public func layout(offset: Double? = nil, centeredWidth: CenteredWidth = .defaultWidth) -> [Placement] {
        let viewOffset = offset ?? self.viewOffset
        let gap = config.gap
        let y = viewport.y + gap
        let h = max(0, viewport.height - 2 * gap)
        // 单窗口与滚动偏移无关，避免增删窗口后的动画把它拉回左边。
        // 居中宽度按这一档的比例算，列宽记录照旧保留。
        if config.centerSingleWindow, columns.count == 1, let col = columns.first {
            return [Placement(window: col.window, frame: centeredFrame(in: viewport, width: centeredWidth),
                              visibility: .visible, isFocused: focusedIndex == 0)]
        }
        let sliver = max(1, config.parking.sliver)
        var result: [Placement] = []
        result.reserveCapacity(columns.count)

        var sx = gap
        for (i, col) in columns.enumerated() {
            let w = resolvedWidth(col.width)
            let screenX = viewport.x + (sx - viewOffset)
            var frame = Rect(x: screenX, y: y, width: w, height: h)
            let vis: Placement.Visibility
            if frame.maxX <= viewport.minX {
                vis = .parkedLeft
                frame.x = viewport.minX - w + min(w, sliver)
            } else if frame.minX >= viewport.maxX {
                vis = .parkedRight
                frame.x = viewport.maxX - min(w, sliver)
            } else if frame.minX >= viewport.minX - 0.5 && frame.maxX <= viewport.maxX + 0.5 {
                vis = .visible
            } else {
                vis = .partial
            }
            result.append(Placement(window: col.window, frame: frame, visibility: vis,
                                    isFocused: i == focusedIndex))
            sx += w + gap
        }
        return result
    }

    /// 菜单栏指示文本，例如 "3/8"。
    public var positionLabel: String {
        guard let f = focusedIndex else { return "–" }
        return "\(f + 1)/\(columns.count)"
    }
}

/// 居中布局：宽度是可用屏宽乘以档位比例，高度铺满可用区，不受列宽和滚动偏移影响。
/// 居中模式、平铺模式下的单窗口、「总是居中」的 App 都用这一份规则，
/// 档位按窗口所属 App 的设置（`CenteredWidth`）。
public func centeredFrame(in viewport: Rect, width: CenteredWidth = .defaultWidth) -> Rect {
    let w = max(0, viewport.width * width.ratio)
    return Rect(x: viewport.midX - w / 2, y: viewport.y,
                width: w, height: max(0, viewport.height))
}
