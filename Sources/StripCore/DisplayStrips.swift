/// 显示器 ID 由平台层提供稳定 UUID；全屏区域用于归属，可用区域用于布局。
public struct Display: Equatable, Sendable {
    public var id: String
    public var frame: Rect
    public var viewport: Rect
    public init(id: String, frame: Rect, viewport: Rect? = nil) {
        self.id = id; self.frame = frame; self.viewport = viewport ?? frame
    }
}

/// 每屏一条条带 + 每屏一层「居中浮层」。
///
/// 三种摆放模式：
/// - `.tiling`：窗口进条带，横向滚动；某屏只剩一个窗口时该窗口居中。
/// - `.centered`：所有窗口都进居中浮层，叠在屏幕正中，不占条带。
/// - `.mixed`：双窗层 + 居中层并存，双窗层的窗口由 `TilePair` 摆放，
///   其余窗口全部进居中浮层，浮在双窗上面。
///
/// 被标记「总是居中」的 App（按 bundleID）在平铺模式下也进浮层。
/// `DisplayStrips` 本身是布局引擎，默认按平铺建模；App 启动时用 `setPolicy`
/// 套上用户的模式（缺省居中）。
public struct DisplayStrips: Sendable {
    public private(set) var displays: [Display] = []
    public private(set) var strips: [String: Strip] = [:]
    public private(set) var activeID: String?
    public private(set) var config: StripConfig

    /// 浮在最上层、始终居中的窗口。
    public struct CenteredWindow: Sendable {
        public var column: Column
        public var displayID: String
        /// 回到条带时插回的位置；nil 表示新开的居中窗口（回条带时排到最后）。
        public var position: Int?
        /// 同一屏内居中窗口的先后顺序：后开的浮在上面。
        public var order: Int
    }
    public private(set) var centered: [CenteredWindow] = []
    public private(set) var focusedCentered: WindowID?

    /// 被停用的窗口（自身最小化，或所属 App 被隐藏）：不参与布局。
    public private(set) var suspended: [WindowID: SuspensionReason] = [:]
    /// 停用前的落脚点：恢复时照原样放回（哪一屏、什么列宽）。
    private var suspendedSlots: [WindowID: SuspendedSlot] = [:]

    private var mode: LayoutMode
    /// bundleID → 摆放规则（居中 / 双窗左 / 双窗右）。
    private var rules: [String: WindowRule] = [:]
    private var bundles: [WindowID: String] = [:]
    /// 每个 App（bundleID）用哪一档居中宽度；没记过的用默认档（中）。
    private var centeredWidths: [String: CenteredWidth] = [:]
    /// 双窗层占用的窗口：它们由双窗层自己摆放，既不进条带也不进居中浮层。
    private var pairWindows: Set<WindowID> = []
    private var sequence = 0

    /// 停用前的落脚点。
    private struct SuspendedSlot {
        var displayID: String?
        var width: ColumnWidth
    }

    public var layoutMode: LayoutMode { mode }
    /// 被标成「总是居中」的 App。
    public var alwaysCenteredApps: Set<String> {
        Set(rules.filter { $0.value == .centered }.keys)
    }

    public init(displays: [Display], config base: StripConfig = StripConfig(), mode: LayoutMode = .tiling) {
        var config = base
        config.centerSingleWindow = (mode == .tiling)
        self.config = config
        self.mode = mode
        updateDisplays(displays)
    }

    public func isCentered(_ window: WindowID) -> Bool {
        centered.contains { $0.column.window == window }
    }

    /// 这个窗口是不是双窗层的窗口（由双窗层摆放，不参与条带和居中浮层）。
    public func isPairWindow(_ window: WindowID) -> Bool { pairWindows.contains(window) }

    public func columns(on displayID: String) -> [Column] {
        let all = (strips[displayID]?.columns ?? []) + centered.filter { $0.displayID == displayID }.map(\.column)
        return all.filter { suspended[$0.window] == nil }
    }

    // MARK: - 策略

    /// 套上新的摆放策略：全局模式 + 每个 App 的规则 + 窗口和 App 的对应关系
    /// + 每个 App 的居中宽度档位。已有窗口会按新策略在条带与浮层之间搬家。
    public mutating func setPolicy(mode: LayoutMode, rules: [String: WindowRule], bundles: [WindowID: String],
                                   widths: [String: CenteredWidth] = [:]) {
        self.mode = mode
        self.rules = rules
        self.bundles = bundles
        self.centeredWidths = widths
        config.centerSingleWindow = (mode == .tiling)
        for id in Array(strips.keys) { strips[id]?.config.centerSingleWindow = config.centerSingleWindow }
        reconcile()
    }

    /// 双窗层占用的窗口集合变了：这些窗口由双窗层摆放，不参与条带和居中浮层。
    public mutating func setPairWindows(_ windows: Set<WindowID>) {
        guard windows != pairWindows else { return }
        pairWindows = windows
        reconcile()
    }

    /// 某个窗口居中时用的宽度档位：按它所属 App 的设置，没设置过的 App 用默认档。
    /// 混合模式下没设过的 App 用窄档：中间那条缝要留给居中浮层，默认「中」会把双窗整个盖住。
    public func centeredWidth(for window: WindowID) -> CenteredWidth {
        let fallback: CenteredWidth = mode == .mixed ? .narrow : .defaultWidth
        guard let bundle = bundles[window] else { return fallback }
        return centeredWidths[bundle] ?? fallback
    }

    /// 只更新窗口与 App 的对应关系（新窗口被接管、App 退出等）。
    public mutating func updateBundles(_ bundles: [WindowID: String]) {
        self.bundles = bundles
        reconcile()
    }

    /// 该窗口是否要浮在屏幕正中：
    /// - 居中模式：全是。
    /// - 平铺模式：只有标了「居中」的 App。
    /// - 混合模式：除双窗层以外的窗口全是。
    private func shouldCenter(_ window: WindowID) -> Bool {
        if pairWindows.contains(window) { return false }
        switch mode {
        case .centered: return true
        case .tiling: return bundles[window].map { rules[$0] == .centered } == true
        case .mixed: return true
        }
    }

    /// 按当前策略在「条带」和「居中浮层」之间搬家。只搬真正需要搬的窗口。
    private mutating func reconcile() {
        let focused = focusedCentered ?? activeStrip?.focusedWindow
        // 1) 浮层里不再该居中的窗口回到条带原位。
        var leaving: [CenteredWindow] = []
        var staying: [CenteredWindow] = []
        for entry in centered {
            if shouldCenter(entry.column.window) { staying.append(entry) } else { leaving.append(entry) }
        }
        centered = staying
        // 位置小的先插，后面插的才不会把它顶走；位置相同时按开窗顺序。
        for entry in leaving.sorted(by: { ($0.position ?? Int.max, $0.order) < ($1.position ?? Int.max, $1.order) }) {
            guard strips[entry.displayID] != nil else {
                centered.append(entry)   // 目标屏幕没了，先留在浮层
                continue
            }
            strips[entry.displayID]?.insert(entry.column, at: entry.position)
        }
        // 2) 条带里该居中的窗口提到浮层。
        for display in displays {
            guard var strip = strips[display.id] else { continue }
            let candidates = strip.columns.enumerated().filter { shouldCenter($0.element.window) }
            guard !candidates.isEmpty else { continue }
            for (index, column) in candidates {
                strip.remove(column.window)
                sequence += 1
                centered.append(CenteredWindow(column: column, displayID: display.id,
                                              position: index, order: sequence))
            }
            strips[display.id] = strip
        }
        if let focused { focus(focused) }
    }

    // MARK: - 查询

    public var activeStrip: Strip? {
        get { activeID.flatMap { strips[$0] } }
        set { if let activeID, let newValue { strips[activeID] = newValue } }
    }

    public func displayID(for window: WindowID) -> String? {
        centered.first { $0.column.window == window }?.displayID
            ?? displays.first { strips[$0.id]?.contains(window) == true }?.id
    }

    /// 优先最大重叠面积；没有重叠时选中心距离最近的一屏。
    public func displayID(for frame: Rect) -> String? {
        displays.min {
            let a = overlap(frame, $0.frame), b = overlap(frame, $1.frame)
            if a != b { return a > b }
            return distance(frame, $0.frame) < distance(frame, $1.frame)
        }?.id
    }

    // MARK: - 增删

    public mutating func insert(_ window: WindowID, on displayID: String?, width: ColumnWidth? = nil,
                                focus: Bool = false, append: Bool = false) {
        guard self.displayID(for: window) == nil,
              let destination = displayID.flatMap({ strips[$0] != nil ? $0 : nil }) ?? activeID else { return }
        if shouldCenter(window) {
            sequence += 1
            centered.append(CenteredWindow(column: Column(window: window, width: width ?? config.defaultWidth),
                                          displayID: destination, position: nil, order: sequence))
        } else if append { strips[destination]?.append(window, width: width) }
        else { strips[destination]?.insert(window, width: width, focus: focus) }
        if focus { self.focus(window) }
    }

    public mutating func remove(_ window: WindowID) {
        guard let id = displayID(for: window) else { return }
        strips[id]?.remove(window)
        centered.removeAll { $0.column.window == window }
        if focusedCentered == window {
            // 焦点窗口没了就交给同屏最新的那个居中窗口。
            focusedCentered = centered.last { $0.displayID == id }?.column.window
        }
    }

    // MARK: - 停用（最小化 / App 隐藏）

    /// 窗口现在是不是停用状态（自身最小化，或所属 App 被隐藏）。
    public func isSuspended(_ window: WindowID) -> Bool { suspended[window] != nil }

    /// 停用的原因；没有停用时是 nil。
    public func suspensionReason(for window: WindowID) -> SuspensionReason? { suspended[window] }

    /// 停用一个窗口：移出布局（不再写位置、不再 raise、不再激活），
    /// 但记住它原来在哪一屏、什么列宽，恢复时照原样放回。
    ///
    /// 停用是幂等的：已经停用的窗口不会被第二次停用改掉原因或落脚点。
    public mutating func suspend(_ window: WindowID, reason: SuspensionReason) {
        guard suspended[window] == nil else { return }
        var display: String?
        var width = config.defaultWidth
        if let entry = centered.first(where: { $0.column.window == window }) {
            display = entry.displayID
            // 居中浮层的实际宽度由 `centeredWidth(for:)` 按 App 的档位算，
            // 这里存的只是列宽槽位，恢复时不必精确。
            width = entry.column.width
        } else if let id = displayID(for: window), let strip = strips[id], let index = strip.index(of: window) {
            display = id
            width = strip.columns[index].width
        }
        suspendedSlots[window] = SuspendedSlot(displayID: display, width: width)
        suspended[window] = reason
        remove(window)
    }

    /// 恢复一个被停用的窗口：放回原来的屏，列宽沿用停用前那一档。
    /// 窗口本来就不是停用状态时返回 false。
    @discardableResult
    public mutating func resume(_ window: WindowID, focus: Bool = false) -> Bool {
        guard let slot = suspendedSlots[window], let reason = suspended[window] else { return false }
        suspendedSlots.removeValue(forKey: window)
        suspended.removeValue(forKey: window)
        let destination = slot.displayID.flatMap { strips[$0] != nil ? $0 : nil } ?? activeID
        insert(window, on: destination, width: slot.width, focus: focus)
        guard displayID(for: window) != nil else {
            // 没放回去（没有可用的屏）：放回停用状态，等屏幕回来再恢复，别把窗口弄丢。
            suspendedSlots[window] = slot
            suspended[window] = reason
            return false
        }
        return true
    }

    /// 彻底忘掉一个窗口（它已经关掉了）：连停用记录一起清掉。
    public mutating func forget(_ window: WindowID) {
        remove(window)
        suspended.removeValue(forKey: window)
        suspendedSlots.removeValue(forKey: window)
    }

    /// 居中窗口只在系统焦点确实落到它时调整；后台窗口等用户切过去再处理。
    /// 内部记住的焦点可能已经过时，不能据此改后台窗口的位置或堆叠顺序。
    /// 平铺窗口仍需一起移动，才能保持条带的列顺序和滚动效果。
    ///
    /// 混合模式例外：居中浮层是常驻的一层（双窗在下面，浮层在上面），
    /// 里面的窗口都要摆到屏幕正中，不等焦点。
    public func shouldApplyLayout(to window: WindowID, systemFocusedWindow: WindowID?) -> Bool {
        guard !isSuspended(window), displayID(for: window) != nil else { return false }
        if centersAllWindows { return true }
        return !isCentered(window) || window == systemFocusedWindow
    }

    /// 混合模式下所有居中窗口都要写位置（居中浮层是常驻的一层）。
    public var centersAllWindows: Bool { mode == .mixed }

    // MARK: - 焦点

    public mutating func focus(_ window: WindowID) {
        guard let id = displayID(for: window) else { return }
        activeID = id
        focusedCentered = isCentered(window) ? window : nil
        if focusedCentered == nil { strips[id]?.focus(window: window) }
    }

    /// 条带焦点左移/右移/跳到首尾；成功后浮层焦点让位给条带上的窗口。
    public mutating func focusLeft() -> Bool {
        focusStep({ $0.focusLeft() }, centeredIndex: { current, count in current.map { $0 - 1 } ?? count - 1 })
    }
    public mutating func focusRight() -> Bool {
        focusStep({ $0.focusRight() }, centeredIndex: { current, _ in current.map { $0 + 1 } ?? 0 })
    }
    public mutating func focusFirst() -> Bool {
        focusStep({ $0.focusFirst() }, centeredIndex: { _, _ in 0 })
    }
    public mutating func focusLast() -> Bool {
        focusStep({ $0.focusLast() }, centeredIndex: { _, count in count - 1 })
    }

    private mutating func focusStep(_ move: (inout Strip) -> Bool,
                                    centeredIndex: (Int?, Int) -> Int) -> Bool {
        // 居中和混合模式都没有可滚动的条带，焦点在居中浮层里循环。
        if mode != .tiling {
            let windows = centered.filter { $0.displayID == activeID }.map(\.column.window)
            let previous = focusedCentered.flatMap { windows.firstIndex(of: $0) }
            let next = centeredIndex(previous, windows.count)
            guard windows.indices.contains(next), next != previous else { return false }
            focus(windows[next])
            return true
        }
        guard let id = activeID, var strip = strips[id] else { return false }
        let moved = move(&strip)
        guard moved || strip.focusedWindow != nil else { return false }
        let leftCentered = focusedCentered != nil
        strips[id] = strip
        focusedCentered = nil
        return moved || leftCentered
    }

    @discardableResult
    public mutating func moveFocusedScreen(by delta: Int) -> Bool {
        if let window = focusedCentered, let entry = centered.firstIndex(where: { $0.column.window == window }),
           let index = displays.firstIndex(where: { $0.id == activeID }), displays.indices.contains(index + delta) {
            centered[entry].displayID = displays[index + delta].id
            activeID = displays[index + delta].id
            return true
        }
        guard let source = activeID, let index = displays.firstIndex(where: { $0.id == source }),
              displays.indices.contains(index + delta), delta != 0,
              let strip = strips[source], let window = strip.focusedWindow,
              let column = strip.columns.first(where: { $0.window == window }) else { return false }
        let target = displays[index + delta].id
        strips[source]?.remove(window)
        strips[target]?.insert(window, width: column.width, focus: true)
        activeID = target
        return true
    }

    // MARK: - 屏幕变化

    /// 拔屏后按最近屏迁移，保留列宽和相对顺序；无屏时保留状态，等待屏幕重新出现。
    public mutating func updateDisplays(_ incoming: [Display]) {
        guard !incoming.isEmpty else { return }
        let oldDisplays = displays
        let oldActive = activeID
        let focused = focusedCentered ?? activeStrip?.focusedWindow
        var seen = Set<String>()
        displays = incoming.filter { seen.insert($0.id).inserted }.sorted {
            if $0.frame.x != $1.frame.x { return $0.frame.x < $1.frame.x }
            if $0.frame.y != $1.frame.y { return $0.frame.y < $1.frame.y }
            return $0.id < $1.id
        }
        for display in displays {
            if strips[display.id] == nil { strips[display.id] = Strip(viewport: display.viewport, config: config) }
            else { strips[display.id]?.setViewport(display.viewport) }
        }
        for old in oldDisplays where !displays.contains(where: { $0.id == old.id }) {
            guard let removed = strips.removeValue(forKey: old.id), let target = displayID(for: old.frame) else { continue }
            for column in removed.columns { strips[target]?.append(column.window, width: column.width) }
        }
        for i in centered.indices where strips[centered[i].displayID] == nil {
            let old = oldDisplays.first { $0.id == centered[i].displayID }
            centered[i].displayID = old.flatMap { displayID(for: $0.frame) } ?? displays[0].id
        }
        activeID = oldActive.flatMap { strips[$0] == nil ? nil : $0 } ?? displays.first?.id
        if let focused { focus(focused) }
    }

    // MARK: - 布局

    /// 屏外窗口优先停靠到没有邻屏的一侧；四周都有屏时选择重叠面积最小的位置。
    public func layout(activeOffset: Double? = nil) -> [Placement] {
        var tiled = displays.flatMap { display -> [Placement] in
            guard let strip = strips[display.id] else { return [] }
            let neighbors = displays.filter { $0.id != display.id }
            return strip.layout(offset: display.id == activeID ? activeOffset : nil,
                                centeredWidth: singleCenteredWidth(on: display.id)).map { placement in
                var p = placement
                let v = display.viewport
                switch p.visibility {
                case .visible: break
                case .partial:
                    // AX 无法裁剪跨屏窗口；有邻屏时把可见窗口约束在所属屏内。
                    if neighbors.contains(where: { overlap(p.frame, $0.frame) > 0 }) {
                        p.frame.x = min(max(p.frame.x, v.minX), max(v.minX, v.maxX - p.frame.width))
                    }
                case .parkedLeft, .parkedRight:
                    let edge = min(max(1, strip.config.parking.sliver), p.frame.width, p.frame.height)
                    let left = Rect(x: v.minX - p.frame.width + edge, y: p.frame.y,
                                    width: p.frame.width, height: p.frame.height)
                    let right = Rect(x: v.maxX - edge, y: p.frame.y,
                                     width: p.frame.width, height: p.frame.height)
                    let bottom = Rect(x: v.minX, y: v.maxY - edge, width: p.frame.width, height: p.frame.height)
                    let top = Rect(x: v.minX, y: v.minY - p.frame.height + edge,
                                   width: p.frame.width, height: p.frame.height)
                    let candidates = p.visibility == .parkedLeft ? [left, right, bottom, top] : [right, left, bottom, top]
                    p.frame = candidates.enumerated().min { a, b in
                        let aOverlap = neighbors.reduce(0) { $0 + overlap(a.element, $1.frame) }
                        let bOverlap = neighbors.reduce(0) { $0 + overlap(b.element, $1.frame) }
                        return aOverlap == bOverlap ? a.offset < b.offset : aOverlap < bOverlap
                    }!.element
                }
                return p
            }
        }
        // 焦点在居中浮层上时，条带上的窗口都不算焦点。
        if focusedCentered != nil {
            tiled = tiled.map { placement in
                var p = placement
                p.isFocused = false
                return p
            }
        }
        return (tiled + centered.compactMap { entry in
            guard let display = displays.first(where: { $0.id == entry.displayID }) else { return nil }
            return Placement(window: entry.column.window,
                             frame: centeredFrame(in: display.viewport, width: centeredWidth(for: entry.column.window)),
                             visibility: .visible, isFocused: entry.column.window == focusedCentered)
        }).filter { suspended[$0.window] == nil && !pairWindows.contains($0.window) }
    }

    /// 平铺模式下某屏只剩一个窗口时它会居中，宽度按那个窗口所属 App 的档位。
    private func singleCenteredWidth(on displayID: String) -> CenteredWidth {
        guard let strip = strips[displayID], strip.config.centerSingleWindow,
              strip.columns.count == 1, let window = strip.columns.first?.window else { return .defaultWidth }
        return centeredWidth(for: window)
    }

    /// 接受 App 的最小宽度限制；只在实际宽度大于请求时修正，避免瞬时回读不断缩列。
    @discardableResult
    public mutating func reconcileWidth(for window: WindowID, actual: Double) -> Bool {
        guard actual.isFinite, actual > 0, let id = displayID(for: window),
              let strip = strips[id], let index = strip.index(of: window),
              actual > strip.width(at: index) + 1, strip.columns[index].width != .fixed(actual) else { return false }
        strips[id]?.setWidth(.fixed(actual), for: window)
        return true
    }

    private func overlap(_ a: Rect, _ b: Rect) -> Double {
        max(0, min(a.maxX, b.maxX) - max(a.minX, b.minX)) * max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY))
    }
    private func distance(_ a: Rect, _ b: Rect) -> Double {
        let dx = a.midX - b.midX, dy = (a.minY + a.height / 2) - (b.minY + b.height / 2)
        return dx * dx + dy * dy
    }
}
