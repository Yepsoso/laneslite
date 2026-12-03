/// 条带上的一列。M0 一列只放一个窗口；M2 再扩展为 stack/tabs（windows: [WindowID]）。
public struct Column: Equatable, Sendable {
    public var window: WindowID
    public var width: ColumnWidth
    public init(window: WindowID, width: ColumnWidth) {
        self.window = window; self.width = width
    }
}

/// 一块显示器上的一条横向条带：窗口列表 + 列宽 + 视口偏移 + 焦点。
///
/// 坐标：条带坐标 sx 从 0 开始向右增长；视口显示条带上 [viewOffset, viewOffset + viewport.width)。
/// 屏幕坐标 = viewport.x + (sx - viewOffset)。
public struct Strip: Equatable, Sendable {
    public private(set) var columns: [Column] = []
    public private(set) var focusedIndex: Int? = nil
    public private(set) var viewOffset: Double = 0
    public var viewport: Rect {
        didSet { clampOffset() }
    }
    public var config: StripConfig

    public init(viewport: Rect, config: StripConfig = StripConfig()) {
        self.viewport = viewport
        self.config = config
    }

    // MARK: - 查询

    public var isEmpty: Bool { columns.isEmpty }
    public var count: Int { columns.count }
    public var focusedWindow: WindowID? { focusedIndex.map { columns[$0].window } }

    public func index(of window: WindowID) -> Int? {
        columns.firstIndex { $0.window == window }
    }

    public func contains(_ window: WindowID) -> Bool { index(of: window) != nil }

    /// 把列宽解析成点数。比例宽度扣除间距：width = p * (vw - gap) - gap。
    public func resolvedWidth(_ width: ColumnWidth) -> Double {
        let gap = config.gap
        let raw: Double
        switch width {
        case .proportion(let p): raw = p * (viewport.width - gap) - gap
        case .fixed(let w): raw = w
        }
        return min(max(0, viewport.width - 2 * gap), max(config.minColumnWidth, raw))
    }

    public func width(at index: Int) -> Double { resolvedWidth(columns[index].width) }

    /// 第 index 列左边缘在条带坐标中的位置（已含前导间距）。
    public func columnX(_ index: Int) -> Double {
        var x = config.gap
        for i in 0..<index { x += width(at: i) + config.gap }
        return x
    }

    /// 条带总宽（含两端间距）。
    public var contentWidth: Double {
        columns.indices.reduce(config.gap) { $0 + width(at: $1) + config.gap }
    }

    private var minOffset: Double {
        guard config.centerMode == .alwaysIncludingEdges, columns.count > 1 else { return 0 }
        return centeredOffset(for: 0)
    }

    public var maxOffset: Double {
        guard config.centerMode == .alwaysIncludingEdges, columns.count > 1 else {
            return max(0, contentWidth - viewport.width)
        }
        return centeredOffset(for: columns.count - 1)
    }

    private func centeredOffset(for index: Int) -> Double {
        columnX(index) + width(at: index) / 2 - viewport.width / 2
    }

    /// 某列在当前视口下是否完整可见。
    public func isFullyVisible(_ index: Int, offset: Double? = nil) -> Bool {
        let off = offset ?? viewOffset
        let x = columnX(index)
        return x >= off - 0.5 && x + width(at: index) <= off + viewport.width + 0.5
    }

    // MARK: - 增删

    /// 新窗口插到焦点列右侧（没有焦点就放末尾）。
    /// - Parameter focus: nil 表示按 config.focusNewWindows 决定；后台窗口传 false 不抢焦点。
    @discardableResult
    public mutating func insert(_ window: WindowID, width: ColumnWidth? = nil, focus: Bool? = nil) -> Int {
        if let existing = index(of: window) { return existing }
        let at = focusedIndex.map { $0 + 1 } ?? columns.count
        columns.insert(Column(window: window, width: width ?? config.defaultWidth), at: at)
        if let f = focusedIndex, f >= at { focusedIndex = f + 1 }
        let shouldFocus = focus ?? config.focusNewWindows
        if shouldFocus || focusedIndex == nil {
            self.focus(index: at)
        } else {
            clampOffset()
        }
        return at
    }

    /// 追加到末尾（启动时收编现有窗口用）。
    public mutating func append(_ window: WindowID, width: ColumnWidth? = nil) {
        guard !contains(window) else { return }
        columns.append(Column(window: window, width: width ?? config.defaultWidth))
        if focusedIndex == nil { focusedIndex = 0 }
        clampOffset()
    }

    /// 在指定位置插入一列：位置越界或为 nil 时排到最后。
    /// 居中的窗口回到条带时用它放回原来的位置。
    public mutating func insert(_ column: Column, at index: Int?) {
        guard !contains(column.window) else { return }
        let at = index.map { min(max(0, $0), columns.count) } ?? columns.count
        columns.insert(column, at: at)
        if let f = focusedIndex, f >= at { focusedIndex = f + 1 }
        clampOffset()
    }

    /// 移除窗口；焦点落到左侧邻居（没有就右侧）。
    public mutating func remove(_ window: WindowID) {
        guard let i = index(of: window) else { return }
        columns.remove(at: i)
        if columns.isEmpty {
            focusedIndex = nil
            viewOffset = 0
            return
        }
        if let f = focusedIndex {
            if f > i { focusedIndex = f - 1 }
            else if f == i { focus(index: max(0, i - 1)) ; return }
        }
        clampOffset()
    }

    // MARK: - 焦点与滚动

    /// 聚焦某列并按 centerMode 滚动视口，返回是否变化。
    @discardableResult
    public mutating func focus(index: Int) -> Bool {
        guard columns.indices.contains(index) else { return false }
        let previous = focusedIndex
        focusedIndex = index
        viewOffset = targetOffset(for: index, previous: previous)
        return previous != index
    }

    @discardableResult
    public mutating func focus(window: WindowID) -> Bool {
        guard let i = index(of: window) else { return false }
        return focus(index: i)
    }

    @discardableResult public mutating func focusLeft() -> Bool {
        guard let f = focusedIndex, f > 0 else { return false }
        return focus(index: f - 1)
    }

    @discardableResult public mutating func focusRight() -> Bool {
        guard let f = focusedIndex, f + 1 < columns.count else { return false }
        return focus(index: f + 1)
    }

    @discardableResult public mutating func focusFirst() -> Bool { focus(index: 0) }
    @discardableResult public mutating func focusLast() -> Bool { focus(index: columns.count - 1) }

    /// 计算让第 index 列可见所需的视口偏移。
    public func targetOffset(for index: Int, previous: Int?) -> Double {
        let x = columnX(index)
        let w = width(at: index)
        let gap = config.gap
        let vw = viewport.width

        func centered() -> Double { clamp(centeredOffset(for: index)) }
        func minimal() -> Double {
            var off = viewOffset
            if w + 2 * gap >= vw || x - gap < off {
                off = x - gap                     // 滑到左边缘（太宽的列也左对齐）
            } else if x + w + gap > off + vw {
                off = x + w + gap - vw            // 滑到右边缘
            }
            return clamp(off)
        }

        switch config.centerMode {
        case .never:
            return minimal()
        case .always, .alwaysIncludingEdges:
            return centered()
        case .onOverflow:
            let off = minimal()
            if let p = previous, p != index, columns.indices.contains(p),
               !isFullyVisible(p, offset: off) {
                return centered()
            }
            return off
        }
    }

    /// 把焦点列居中（⌃⌥⇧C）。
    public mutating func centerFocused() {
        guard let f = focusedIndex else { return }
        viewOffset = clamp(centeredOffset(for: f))
    }

    /// 触控板/滚轮连续滚动：直接平移视口，不改焦点。
    public mutating func scroll(by dx: Double) {
        viewOffset = clamp(viewOffset + dx)
    }

    /// 手势结束后吸附：选中心点离视口中心最近的列，聚焦它并让它完整可见。
    /// 返回新的焦点窗口。
    @discardableResult
    public mutating func snapToNearest() -> WindowID? {
        guard !columns.isEmpty else { return nil }
        let center = viewOffset + viewport.width / 2
        var best = 0
        var bestDist = Double.infinity
        for i in columns.indices {
            let d = abs(columnX(i) + width(at: i) / 2 - center)
            if d < bestDist { bestDist = d; best = i }
        }
        let previous = focusedIndex
        focusedIndex = best
        if config.centerMode == .alwaysIncludingEdges || !isFullyVisible(best) {
            viewOffset = targetOffset(for: best, previous: previous)
        }
        return columns[best].window
    }

    // MARK: - 移动与宽度

    @discardableResult public mutating func moveFocusedLeft() -> Bool { moveFocused(by: -1) }
    @discardableResult public mutating func moveFocusedRight() -> Bool { moveFocused(by: 1) }

    private mutating func moveFocused(by delta: Int) -> Bool {
        guard let f = focusedIndex else { return false }
        let t = f + delta
        guard columns.indices.contains(t) else { return false }
        columns.swapAt(f, t)
        focus(index: t)
        return true
    }

    /// ⌃⌥R：在预设宽度间循环（当前宽度不在预设里就跳到第一个比它大的）。
    public mutating func cycleFocusedWidth() {
        guard let f = focusedIndex, !config.presetWidths.isEmpty else { return }
        let presets = config.presetWidths
        let next: Double
        switch columns[f].width {
        case .proportion(let p):
            if let i = presets.firstIndex(where: { abs($0 - p) < 0.001 }) {
                next = presets[(i + 1) % presets.count]
            } else {
                next = presets.first(where: { $0 > p }) ?? presets[0]
            }
        case .fixed(let w):
            let current = (w + config.gap) / (viewport.width - config.gap)
            next = presets.first(where: { $0 > current + 0.001 }) ?? presets[0]
        }
        columns[f].width = .proportion(next)
        viewOffset = targetOffset(for: f, previous: f)
    }

    /// 设置某窗口的列宽（例如回读到 App 实际宽度后改成 .fixed）。
    public mutating func setWidth(_ width: ColumnWidth, for window: WindowID) {
        guard let i = index(of: window) else { return }
        columns[i].width = width
        if let f = focusedIndex { viewOffset = targetOffset(for: f, previous: f) }
        clampOffset()
    }

    /// 窗口挪到新视口（换显示器 / 分辨率改变）。
    public mutating func setViewport(_ rect: Rect) {
        viewport = rect
        if let f = focusedIndex { viewOffset = targetOffset(for: f, previous: f) }
    }

    // MARK: - 内部

    private func clamp(_ off: Double) -> Double { min(max(minOffset, off), maxOffset) }
    private mutating func clampOffset() { viewOffset = clamp(viewOffset) }
}
