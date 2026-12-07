#if os(macOS)
import AppKit
import ApplicationServices
import StripCore

/// 把 StripCore 的纯逻辑和 macOS 窗口粘在一起：
/// 事件（新窗口/关窗/焦点/快捷键/手势）→ 改 Strip → layout() → 用 AX 写回窗口位置尺寸。
final class StripController {
    enum Action {
        case focusLeft, focusRight, focusFirst, focusLast
        case moveLeft, moveRight, screenPrevious, screenNext
        case cycleWidth, center, toggleFloat, toggleAlwaysCentered, cycleCenteredWidth
        case toggleMixed, cyclePairWidth
    }

    /// 菜单栏要显示的状态：按钮上的短标签 + 菜单里的详细说明。
    struct StatusState {
        var short: String
        var detail: String
        var paused: Bool
        var isPairActive: Bool
        /// 当前 App 的居中宽度档位；没有焦点 App 时是默认档（中）。
        var centeredWidth: CenteredWidth = .defaultWidth
        /// 当前焦点 App 的显示名；没有焦点 App 时是 nil。
        var centeredWidthAppName: String?
        /// 实际生效的「循环居中宽度」快捷键；一个候选键都没注册上时是 nil。
        var widthShortcut: String?
        /// 实际生效的「循环双窗宽度」快捷键；一个候选键都没注册上时是 nil。
        var pairWidthShortcut: String?
        /// 当前焦点 App 的 bundleID；没有焦点 App 时是 nil。
        var focusedBundleID: String?
        /// 双窗左、右两侧各自的宽度档位。
        var pairWidthLeft: CenteredWidth = .defaultWidth
        var pairWidthRight: CenteredWidth = .defaultWidth
    }

    var onStateChange: ((StatusState) -> Void)?

    private(set) var modes = WindowModes(defaults: .standard)
    var onModesChange: ((WindowModes) -> Void)?
    private var desktop: DisplayStrips
    private var strip: Strip {
        get { desktop.activeStrip ?? Strip(viewport: Rect(x: 0, y: 0, width: 1440, height: 900)) }
        set { desktop.activeStrip = newValue }
    }
    private var windows: [WindowID: AXWindow] = [:]
    private var floating: [AXWindow] = []
    /// 停用时刻：兜底恢复前要等 AX / 工作区的状态落定（见 `syncActivity`）。
    private var suspendedAt: [WindowID: Date] = [:]
    private var originalFrames: [WindowID: CGRect] = [:]
    private var pair = TilePair()
    private var isPairActive: Bool { !pair.isEmpty }
    /// 窗口获得焦点的先后顺序：混合模式下同一侧有多个候选时，最近聚焦的占位。
    private var focusRank: [WindowID: Int] = [:]
    private var focusCounter = 0

    private func noteFocus(_ id: WindowID) {
        focusCounter += 1
        focusRank[id] = focusCounter
    }

    /// 菜单按窗口而不是按 App 选择，同一个 App 的多个窗口也能分别选。
    func tileCandidates() -> [(WindowID, String)] {
        windows.compactMap { id, w in
            guard w.isTileable else { return nil }
            let app = NSRunningApplication(processIdentifier: w.pid)?.localizedName ?? "App"
            return (id, "\(app) — \(w.title ?? "未命名窗口")")
        }.sorted { $0.1 < $1.1 }
    }

    func selectTile(_ id: WindowID, slot: Int) {
        guard pair.slots.indices.contains(slot), let w = windows[id], w.isTileable else { return }
        pair.assign(id, to: slot, width: modes.pairWidth(for: slot), displayID: displayID(for: w))
        modes.setMode(.tiling)
        modesChanged()
        if !paused { w.focus() }
    }

    /// 双窗左右两侧各自所在屏幕的可用区；空槽借用另一侧。
    private func pairViewports() -> [Rect] {
        var out: [Rect] = []
        for slot in 0...1 {
            guard let id = pair.slots[slot],
                  let displayID = desktop.displayID(for: id),
                  let display = desktop.displays.first(where: { $0.id == displayID }) else { continue }
            out.append(display.viewport)
        }
        guard let first = out.first else { return [] }
        while out.count < 2 { out.append(first) }
        return out
    }

    /// 切入窗口之前先核对旧槽位，避免把已经空出的区域当成仍被占用。
    private func focusTile(_ id: WindowID) {
        let viewports = pairViewports()
        if !viewports.isEmpty {
            let targets = pair.frames(in: viewports, gap: desktop.config.gap)
            var frames: [WindowID: Rect] = [:]
            for (slot, current) in pair.slots.enumerated() {
                guard let current, let w = windows[current],
                      !w.isMinimized, !w.appIsHidden, !w.isFullScreen else { continue }
                // 读不到位置或正在重试写入时，暂时保留槽位。
                frames[current] = layoutRetry != nil
                    ? targets[slot] : w.frame.map { Rect(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height) }
                        ?? targets[slot]
            }
            pair.reconcile(current: frames, targets: targets)
        }
        pair.focus(id)
    }

    private func writePair(retryOnFailure: Bool) {
        // 用户正在拖窗口时不能写回：布局跟用户抢，窗口会被拽回原位。
        guard !suppressLayoutWrites else { return }
        let viewports = pairViewports()
        guard !viewports.isEmpty else { return }
        let frames = pair.frames(in: viewports, gap: desktop.config.gap)
        for (slot, id) in pair.slots.enumerated() {
            guard let id, let w = windows[id], !w.isMinimized,
                  !w.appIsHidden, !w.isFullScreen else { continue }
            let frame = frames[slot].cgRect
            if !w.applyFrame(frame), retryOnFailure { scheduleLayoutRetry() }
        }
    }

    /// 双窗层占用的窗口集合：它们由双窗层自己摆放，不参与条带和居中浮层。
    private var pairOwnedWindows: Set<WindowID> {
        Set(pair.slots.compactMap { $0 })
    }

    /// 混合模式：按规则决定左右两个槽位装哪个窗口。
    /// 同一侧有多个候选时，最近获得焦点的那个占位；其余窗口留给居中浮层。
    private func syncMixedPair() {
        var left: WindowID?
        var right: WindowID?
        for (id, w) in windows {
            guard w.isTileable, !desktop.isSuspended(id),
                  let bundle = bundleID(for: id),
                  let slot = modes.rule(for: bundle)?.pairSlot else { continue }
            let current = slot == 0 ? left : right
            if let current {
                let rank = focusRank[id] ?? 0
                let currentRank = focusRank[current] ?? 0
                // 焦点更新过的优先；一样新就按窗口序号定一个稳定的顺序。
                guard rank > currentRank || (rank == currentRank && id.raw < current.raw) else { continue }
            }
            if slot == 0 { left = id } else { right = id }
        }
        let desired = [left, right]
        var changed = false
        for slot in 0...1 {
            if pair.slots[slot] != desired[slot] { changed = true; break }
            if desired[slot] != nil, pair.widths[slot] != modes.pairWidth(for: slot) { changed = true; break }
        }
        guard changed else { return }
        pair = TilePair()
        for (slot, id) in desired.enumerated() {
            guard let id else { continue }
            pair.assign(id, to: slot, width: modes.pairWidth(for: slot), displayID: desktop.displayID(for: id))
        }
    }

    /// 双窗模式下把其余窗口停靠到屏外：双窗之外不留任何遮挡。
    /// 居中浮层里的窗口不动，它本来就该浮在上面。
    private func parkOthers(retryOnFailure: Bool) {
        let sliver = max(1, desktop.config.parking.sliver)
        for (id, w) in windows {
            if pair.slots.contains(id) { continue }
            if desktop.isCentered(id) { continue }
            guard !w.isMinimized, !w.appIsHidden, !w.isFullScreen,
                  !desktop.isSuspended(id), let size = w.size else { continue }
            guard let displayID = desktop.displayID(for: id),
                  let display = desktop.displays.first(where: { $0.id == displayID }) else { continue }
            let frame = Rect(x: display.viewport.minX - size.width + min(size.width, sliver),
                             y: display.viewport.y, width: size.width, height: size.height)
            if !w.applyFrame(frame.cgRect), retryOnFailure { scheduleLayoutRetry() }
        }
    }

    private var nextID = 1
    private var paused = false
    /// 实际生效的「循环居中宽度」快捷键显示名（⌃⌥W 被占用时会是备用键）。
    private(set) var widthShortcut: String?
    /// 实际生效的「循环双窗宽度」快捷键显示名（⌃⌥V 被占用时会是备用键）。
    private(set) var pairWidthShortcut: String?

    private let tracker = WindowTracker()
    private let hotKeys = HotKeyCenter()
    private let scrollTap = ScrollGestureTap()
    private var screenToken: NSObjectProtocol?
    private let sessionStore = SessionStore()
    private var saveTimer: Timer?
    private var layoutRetry: Timer?

    /// 滚动动画：AX 每次 set 都是一次跨进程同步调用，窗口多时帧率上不去，所以默认帧数很少。
    private let animationFrames = 6
    private var animationTimer: Timer?

    init(config: StripConfig = StripConfig(centerMode: .alwaysIncludingEdges)) {
        desktop = DisplayStrips(displays: ScreenGeometry.displays, config: config, mode: modes.mode)
        desktop.setPolicy(mode: modes.mode, rules: modes.rules, bundles: [:], widths: modes.widths)
    }

    // MARK: - 生命周期

    func start() {
        tracker.onEvent = { [weak self] in self?.handle($0) }
        tracker.start()
        adoptExistingWindows()

        // 注册默认快捷键；⌃⌥W 被别的 App 抢走时会自动退到备用键，这里记住实际生效的那个。
        let shortcuts = DefaultKeymap.install(on: hotKeys, controller: self)
        widthShortcut = shortcuts.width
        pairWidthShortcut = shortcuts.pairWidth

        scrollTap.onScroll = { [weak self] dx in self?.scrollBy(dx) }
        scrollTap.onScrollEnd = { [weak self] in self?.snapAfterScroll() }

        screenToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screensChanged() }

        apply(animated: false)
    }

    /// 启动时按窗口当前 x 坐标从左到右收编，尽量保持用户原来的左右顺序。
    private func adoptExistingWindows() {
        let candidates = tracker.allWindows()
            .filter { $0.isTileable }
            .sorted { ($0.position?.x ?? 0) < ($1.position?.x ?? 0) }
        let live = candidates.map { w in
            SessionWindow(window: register(w), identity: identity(for: w), displayID: displayID(for: w))
        }
        let saved = sessionStore.load() ?? Session(strips: [])
        desktop = saved.restore(displays: desktop.displays, windows: live,
                                config: desktop.config, mode: modes.mode)
        refreshPolicy()
        if let f = tracker.focusedWindow(), let id = id(for: f.element) {
            desktop.focus(id)
        }
    }

    func restoreOriginalFrames() {
        saveTimer?.invalidate()
        saveSession()
        animationTimer?.invalidate()
        layoutRetry?.invalidate()
        stopMouseWatch()
        if let screenToken { NotificationCenter.default.removeObserver(screenToken) }
        scrollTap.stop()
        hotKeys.unregisterAll()
        tracker.stop()
        for (id, frame) in originalFrames {
            // 隐藏 / 最小化的窗口不碰：写位置会把它们叫回屏幕。
            guard let w = windows[id], !w.appIsHidden, !w.isMinimized, !w.isFullScreen,
                  !desktop.isSuspended(id) else { continue }
            w.setFrame(frame)
        }
    }

    func togglePause() {
        paused.toggle()
        if paused {
            animationTimer?.invalidate()
            layoutRetry?.invalidate()
            layoutRetry = nil
            stopMouseWatch()
            // 暂停时把屏外窗口拉回来，免得用户找不到。
            scrollTap.stop()
            for (id, frame) in originalFrames {
                // 隐藏 / 最小化的窗口不碰：写位置会把它们叫回屏幕。
                guard let w = windows[id], !w.appIsHidden, !w.isMinimized, !w.isFullScreen,
                      !desktop.isSuspended(id) else { continue }
                w.setFrame(frame)
            }
            notify()
            return
        }
        retileAll()
    }

    /// 切换全局模式（居中 / 平铺 / 混合），已有窗口立刻重排一次。
    func setMode(_ mode: LayoutMode) {
        pair = TilePair()
        modes.setMode(mode)
        refreshSystemFocus()
        modesChanged()
    }

    /// 给某个 App 定规则；rule 传 nil 表示清掉规则（跟着全局模式走）。
    func setRule(_ rule: WindowRule?, for bundleID: String) {
        guard !bundleID.isEmpty else { return }
        guard modes.rule(for: bundleID) != rule else { return }
        applyRule(rule, for: bundleID)
        modesChanged()
    }

    /// 改某个 App 的规则（nil = 清掉，跟随全局模式）。
    private func applyRule(_ rule: WindowRule?, for bundleID: String) {
        if let rule { modes.setRule(rule, for: bundleID) } else { modes.removeRule(for: bundleID) }
        // 显式 App 规则优先于手动浮动；把该 App 的可管理窗口重新接管。
        if let focused = tracker.focusedWindow(),
           NSRunningApplication(processIdentifier: focused.pid)?.bundleIdentifier == bundleID {
            let matching = floating.filter { $0.pid == focused.pid }
            floating.removeAll { $0.pid == focused.pid }
            for w in matching { _ = adopt(w, focus: w.same(as: focused.element)) }
        }
    }

    /// 双窗某一侧的宽度档位（0 = 左，1 = 右）。
    func setPairWidth(_ width: CenteredWidth, for side: Int) {
        guard modes.pairWidth(for: side) != width else { return }
        modes.setPairWidth(width, for: side)
        pair.setWidth(width, for: side)
        modesChanged()
    }

    /// ⌃⌥V：在窄 → 中 → 宽之间循环双窗宽度（当前该调的那一侧）。
    func cyclePairWidth() {
        let side = focusedPairSide()
        modes.cyclePairWidth(for: side)
        pair.setWidth(modes.pairWidth(for: side), for: side)
        modesChanged()
    }

    /// 当前该调哪一侧：混合模式看焦点窗口的规则，其余看当前选中的槽。
    private func focusedPairSide() -> Int {
        if modes.mode == .mixed, let bundle = focusedBundleID(),
           let slot = modes.rule(for: bundle)?.pairSlot { return slot }
        return pair.selected
    }

    /// bundleID 对应的 App 名称；App 没在运行时用 bundleID 兜底。
    func displayName(for bundleID: String) -> String {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first?.localizedName ?? bundleID
    }

    private func refreshPolicy() {
        let bundles = windows.compactMapValues { NSRunningApplication(processIdentifier: $0.pid)?.bundleIdentifier }
        desktop.setPolicy(mode: modes.mode, rules: modes.rules, bundles: bundles, widths: modes.widths)
    }

    private func modesChanged() {
        modes.save(to: .standard)
        refreshPolicy()
        apply(animated: false)
        onModesChange?(modes)
    }

    /// ⌃⌥C：把当前窗口所属的 App 标成「总是居中」，再按一次取消。
    private func toggleAlwaysCentered() {
        guard let bundleID = focusedBundleID() else { return }
        setRule(modes.rule(for: bundleID) == .centered ? nil : .centered, for: bundleID)
    }

    /// 当前窗口所属的 App：优先用系统焦点窗口，没有就用 LanesLite 自己的焦点窗口。
    private func focusedBundleID() -> String? {
        if let focused = tracker.focusedWindow(),
           let bundle = NSRunningApplication(processIdentifier: focused.pid)?.bundleIdentifier { return bundle }
        if let id = desktop.focusedCentered ?? strip.focusedWindow, let w = windows[id],
           let bundle = NSRunningApplication(processIdentifier: w.pid)?.bundleIdentifier { return bundle }
        return nil
    }

    /// 某个被接管的窗口属于哪个 App。
    private func bundleID(for id: WindowID) -> String? {
        guard let w = windows[id] else { return nil }
        return NSRunningApplication(processIdentifier: w.pid)?.bundleIdentifier
    }

    /// 菜单里直接给当前 App 选一档居中宽度。
    func setCenteredWidth(_ width: CenteredWidth) {
        guard let bundleID = focusedBundleID() else { return }
        guard modes.width(for: bundleID) != width else { return }
        modes.setWidth(width, for: bundleID)
        modesChanged()
    }

    /// ⌃⌥W：在窄 → 中 → 宽之间循环，记下这个 App 的选择，并马上重新居中。
    func cycleCenteredWidth() {
        guard let bundleID = focusedBundleID() else { return }
        modes.cycleWidth(for: bundleID)
        modesChanged()
    }

    func retileAll() {
        paused = false
        for (id, w) in Array(windows) {
            if w.isInvalid { unregister(id) }
        }
        syncActivity()
        refreshSystemFocus()
        apply(animated: false)
    }

    private func refreshSystemFocus() {
        guard let w = tracker.refreshFrontmostWindow() else { return }
        _ = adopt(w, focus: false)
        if let id = id(for: w.element) { desktop.focus(id) }
    }

    // MARK: - 动作（快捷键）

    func perform(_ action: Action) {
        if case .toggleAlwaysCentered = action { toggleAlwaysCentered(); return }
        // 宽度档位是「记住设置」，暂停时也允许改，恢复后按新档位摆放。
        if case .cycleCenteredWidth = action { cycleCenteredWidth(); return }
        if case .cyclePairWidth = action { cyclePairWidth(); return }
        if case .toggleMixed = action {
            setMode(modes.mode == .mixed ? .tiling : .mixed)
            return
        }
        guard !paused else { return }
        syncActivity()
        // 手动双窗（平铺模式）时方向键换的是左右槽位；
        // 混合模式的双窗由规则决定，方向键在居中浮层里循环。
        if isPairActive, modes.mode != .mixed {
            let slot: Int
            switch action {
            case .focusLeft, .focusFirst: slot = 0
            case .focusRight, .focusLast: slot = 1
            default: return
            }
            if let id = pair.slots[slot], let w = windows[id],
               !w.isMinimized, !w.appIsHidden, !w.isFullScreen {
                focusTile(id)
                apply(animated: false)
                w.focus()
            }
            return
        }
        let before = strip.viewOffset
        let previousDisplay = desktop.activeID
        switch action {
        case .focusLeft: desktop.focusLeft()
        case .focusRight: desktop.focusRight()
        case .focusFirst: desktop.focusFirst()
        case .focusLast: desktop.focusLast()
        case .moveLeft: if desktop.focusedCentered == nil { strip.moveFocusedLeft() }
        case .moveRight: if desktop.focusedCentered == nil { strip.moveFocusedRight() }
        case .screenPrevious: desktop.moveFocusedScreen(by: -1)
        case .screenNext: desktop.moveFocusedScreen(by: 1)
        case .cycleWidth: if desktop.focusedCentered == nil { strip.cycleFocusedWidth() }
        case .center: if desktop.focusedCentered == nil { strip.centerFocused() }
        case .toggleFloat: toggleFloat(); return
        case .toggleAlwaysCentered: return
        case .cycleCenteredWidth: return
        case .toggleMixed, .cyclePairWidth: return
        }
        apply(animated: previousDisplay == desktop.activeID, from: before)
        focusCurrentWindow()
    }

    private func toggleFloat() {
        if let f = tracker.focusedWindow(), let id = id(for: f.element), let w = windows[id] {
            // 浮动：移出条带，放回接管前的位置。
            let original = originalFrames[id]
            desktop.remove(id)
            unregister(id, keepWatching: true)
            floating.append(w)
            if let original { w.setFrame(original) }
            w.focus()
        } else if let f = tracker.focusedWindow(),
                  let i = floating.firstIndex(where: { $0.same(as: f.element) }) {
            let w = floating.remove(at: i)
            desktop.insert(register(w), on: displayID(for: w), focus: true)
        }
        apply(animated: false)
    }

    // MARK: - 混合模式：手动拖动窗口

    /// 左键当前是否按着。同步读当前状态，鼠标刚按下那一刻就能查准，
    /// 不用等事件通知——否则窗口会在手指碰到它的瞬间就被布局拽回原位。
    private var leftMouseDown: Bool {
        CGEventSource.buttonState(.combinedSessionState, button: .left)
            // NSEvent 的按钮位里，左键是第 0 位；两处都查一遍更稳。
            || (NSEvent.pressedMouseButtons & 1) != 0
    }

    /// 用户正在拖窗口时，布局不写回位置。
    private var suppressLayoutWrites: Bool {
        modes.mode == .mixed && leftMouseDown
    }

    /// 拖动开始时各窗口的实际位置：用来判断用户到底拖了哪个。
    private var dragBaseline: [WindowID: Rect] = [:]
    private var mouseWasDown = false
    private var mouseTimer: Timer?

    private func startMouseWatch() {
        guard mouseTimer == nil else { return }
        mouseTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.pollMouse()
        }
    }

    private func stopMouseWatch() {
        mouseTimer?.invalidate()
        mouseTimer = nil
        mouseWasDown = false
        dragBaseline = [:]
    }

    /// 盯着鼠标：按下时记下各窗口的位置，松开时判断用户拖了哪个窗口。
    private func pollMouse() {
        let down = leftMouseDown
        guard down != mouseWasDown else { return }
        mouseWasDown = down
        if down {
            dragBaseline = snapshotFrames()
        } else {
            let baseline = dragBaseline
            dragBaseline = [:]
            finishDrag(baseline: baseline)
        }
    }

    /// 各窗口当前的实际位置。
    private func snapshotFrames() -> [WindowID: Rect] {
        var out: [WindowID: Rect] = [:]
        for (id, w) in windows {
            guard let f = w.frame else { continue }
            out[id] = Rect(x: f.minX, y: f.minY, width: f.width, height: f.height)
        }
        return out
    }

    /// 松开鼠标：把用户拖过的那个窗口落到最相近的预设位置。
    private func finishDrag(baseline: [WindowID: Rect], attempt: Int = 0) {
        guard modes.mode == .mixed else { apply(animated: false); return }
        let dragged = MixedSnap.draggedWindow(baseline: baseline, current: snapshotFrames())
        // AX 报的位置可能还没跟上手：过一会儿再读一次再判断。
        guard let dragged else {
            guard attempt < 3 else {
                // 只是点了一下：不算拖动，按原样重排一次。
                apply(animated: false)
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                self?.finishDrag(baseline: baseline, attempt: attempt + 1)
            }
            return
        }
        snapDragged(dragged.window, to: dragged.frame)
    }

    /// 把拖完的窗口落到最相近的预设：定下它是双窗左 / 双窗右 / 居中，
    /// 宽度取最接近的一档，然后重排一次。
    private func snapDragged(_ id: WindowID, to frame: Rect) {
        guard modes.mode == .mixed, let bundle = bundleID(for: id) else {
            apply(animated: false)
            return
        }
        guard let displayID = desktop.displayID(for: frame),
              let display = desktop.displays.first(where: { $0.id == displayID }),
              let placement = MixedSnap.nearest(to: frame, in: display.viewport) else {
            apply(animated: false)
            return
        }
        noteFocus(id)
        // 拖到别的屏：模型里的归属屏也要换，否则下一轮布局会把它拽回原来那块屏。
        if desktop.displayID(for: id) != displayID {
            pair.remove(id)
            desktop.remove(id)
            desktop.insert(id, on: displayID, focus: false)
        }
        switch placement.slot {
        case .left:
            modes.setPairWidth(placement.width, for: 0)
            applyRule(.pairLeft, for: bundle)
        case .right:
            modes.setPairWidth(placement.width, for: 1)
            applyRule(.pairRight, for: bundle)
        case .center:
            modes.setWidth(placement.width, for: bundle)
            // 居中就是「没指定双窗规则」，不留「总是居中」那条，免得影响平铺模式。
            applyRule(nil, for: bundle)
        }
        modesChanged()
    }

    // MARK: - 滚动手势

    private func scrollBy(_ dx: Double) {
        guard !paused, modes.mode == .tiling, !isPairActive else { return }
        animationTimer?.invalidate()
        strip.scroll(by: dx)
        apply(animated: false)
    }

    private func snapAfterScroll() {
        guard !paused, modes.mode == .tiling, !isPairActive else { return }
        let before = strip.viewOffset
        strip.snapToNearest()
        if let id = strip.focusedWindow { desktop.focus(id) }
        apply(animated: true, from: before)
        focusCurrentWindow()
    }

    // MARK: - 窗口事件

    private func handle(_ event: WindowTracker.Event) {
        switch event {
        case .created(let w):
            // 只有前台 App 新开的窗口才抢焦点；后台冒出来的窗口安静地进条。
            let isFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == w.pid
                && tracker.focusedWindow()?.same(as: w.element) == true
            let before = strip.viewOffset
            guard adopt(w, focus: isFront) else { return }
            if isFront, !paused, isPairActive, let id = id(for: w.element) { focusTile(id) }
            apply(animated: true, from: before)

        case .deminimized(let w):
            // 恢复通知到了，窗口确实回来了：放回条带。
            // 这里不拿「没有最小化」当门槛——AX 的 isMinimized 可能还没更新，
            // 拿它当门槛窗口就永远回不来。
            let isFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == w.pid
                && tracker.focusedWindow()?.same(as: w.element) == true
            let before = strip.viewOffset
            guard adopt(w, focus: isFront, ignoringMinimized: true) else { return }
            if isFront, !paused, isPairActive, let id = id(for: w.element) { focusTile(id) }
            apply(animated: true, from: before)
            scheduleActivityRecheck()

        case .minimized(let element):
            // 最小化：停用这个窗口——布局跳过它，不写位置、不 raise、不激活。
            // 停用前的屏和列宽记在 DisplayStrips 里，恢复时照原样放回。
            guard let id = id(for: element) else { return }
            suspendWindow(id, reason: .minimized)
            apply(animated: false)
            scheduleActivityRecheck()

        case .appHidden(let pid):
            // ⌘H 隐藏的 App：它的窗口全部停用。
            // 不停用的话，下一次重排会给这些窗口写位置，把隐藏的 App 叫回屏幕；
            // 一次布局同时写好几个隐藏 App 的窗口，就是「一下子弹出好几个程序」。
            for (id, w) in windows where w.pid == pid {
                suspendWindow(id, reason: .hidden)
            }
            apply(animated: false)
            scheduleActivityRecheck()

        case .appUnhidden(let pid):
            // 重新出现：把它还在的窗口放回条带（仍然最小化的保持停用）。
            for w in tracker.windows(of: pid) where w.isTileable {
                _ = adopt(w, focus: false)
            }
            apply(animated: false)
            scheduleActivityRecheck()

        case .destroyed(let element):
            floating.removeAll { $0.same(as: element) }
            guard let id = id(for: element) else { return }
            desktop.remove(id)
            unregister(id)
            apply(animated: false)

        case .appTerminated(let pid):
            for (id, w) in Array(windows) where w.pid == pid {
                desktop.remove(id)
                unregister(id)
            }
            floating.removeAll { $0.pid == pid }
            apply(animated: false)

        case .titleChanged:
            scheduleSave()

        case .focused(let w):
            // 用户点击、⌘Tab、Dock 等改变了焦点：让条带滚到它。
            guard tracker.focusedWindow()?.same(as: w.element) == true else { return }
            _ = adopt(w, focus: false)
            guard let id = id(for: w.element) else { return }
            let before = strip.viewOffset
            let previousDisplay = desktop.activeID
            noteFocus(id)
            desktop.focus(id)
            if !paused, isPairActive, w.isTileable { focusTile(id) }
            apply(animated: previousDisplay == desktop.activeID, from: before)
        }
    }

    /// 停用一个窗口：移出布局、不写位置、不 raise、不激活，并记下停用时刻。
    private func suspendWindow(_ id: WindowID, reason: SuspensionReason) {
        let wasSuspended = desktop.isSuspended(id)
        desktop.suspend(id, reason: reason)
        removeFromPair(id)
        if !wasSuspended { suspendedAt[id] = Date() }
    }

    /// 活动状态变化后稍后再核一次。
    ///
    /// AX 和工作区的状态比通知晚一点落定，紧接着的那次布局可能读到旧值，
    /// 窗口会卡在条带外（或刚停用的又被当成「已恢复」）。过一会儿再查一次就稳了。
    private func scheduleActivityRecheck() {
        let delay = WindowActivity.resumeGracePeriod + 0.15
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.apply(animated: false)
        }
    }

    private func screensChanged() {
        desktop.updateDisplays(ScreenGeometry.displays)
        apply(animated: false)
    }

    // MARK: - 写回窗口

    /// 计算布局并写回。animated 时在 [from, 当前偏移] 之间插几帧。
    private func apply(animated: Bool, from: Double? = nil, retryOnFailure: Bool = true) {
        defer { notify(); scheduleSave() }
        guard !paused else { return }
        animationTimer?.invalidate()
        layoutRetry?.invalidate()
        layoutRetry = nil
        syncActivity()

        if modes.mode == .tiling && !isPairActive { scrollTap.start() }
        else { scrollTap.stop() }

        // 只有混合模式才让用户手动拖窗口，其他模式维持原来的自动摆放。
        if modes.mode == .mixed { startMouseWatch() }
        else { stopMouseWatch() }

        // 混合模式：按规则决定左右槽位装谁；双窗层的窗口不参与条带和居中浮层。
        if modes.mode == .mixed { syncMixedPair() }
        desktop.setPairWindows(pairOwnedWindows)

        if isPairActive {
            // 双窗先摆到左右两侧，居中浮层再盖在上面（混合模式）。
            writePair(retryOnFailure: retryOnFailure)
            write(desktop.layout().filter { desktop.isCentered($0.window) },
                  retryOnFailure: retryOnFailure)
            if modes.mode != .mixed {
                // 手动双窗：其余窗口停靠到屏外，别挡住双窗。
                parkOthers(retryOnFailure: retryOnFailure)
            }
            return
        }

        let target = strip.viewOffset
        guard animated, let from, abs(from - target) > 1, animationFrames > 1 else {
            write(desktop.layout(), retryOnFailure: retryOnFailure)
            return
        }
        var frame = 0
        animationTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            frame += 1
            let p = min(1, Double(frame) / Double(self.animationFrames))
            let eased = 1 - pow(1 - p, 3)                 // ease-out cubic
            let off = from + (target - from) * eased
            // 中间帧只动“在屏上或将要上屏”的窗口，减少 AX 调用次数。
            let placements = self.desktop.layout(activeOffset: off)
            if p >= 1 {
                self.write(placements, retryOnFailure: retryOnFailure)
            } else {
                self.write(placements.filter { $0.visibility == .visible || $0.visibility == .partial },
                           reconcile: false, retryOnFailure: false)
            }
            if p >= 1 { t.invalidate() }
        }
    }

    private func scheduleLayoutRetry() {
        guard layoutRetry == nil else { return }
        layoutRetry = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            self?.apply(animated: false, retryOnFailure: false)
        }
    }

    /// 每次布局前的兜底：自身最小化、或所属 App 被隐藏的窗口一律停用，
    /// 已经恢复的放回条带。
    ///
    /// 通知不是每次都到（有些 App 不发 AX 通知，通知本身也是异步的），
    /// 所以每次布局都实地查一遍：布局里出现最小化 / 隐藏的窗口，
    /// 给它们写位置就会把它们叫回屏幕——这正是「自己弹回来」和
    /// 「一下子弹出好几个程序」的来源。
    ///
    /// 刚停用不久的不急着恢复：AX 和工作区的状态比通知晚一点落定，
    /// 这会儿读到的「没最小化」还是旧值，信它就把刚最小化的窗口写回屏幕了。
    private func syncActivity() {
        let now = Date()
        for (id, w) in windows {
            let activity = WindowActivity.resolve(isMinimized: w.isMinimized,
                                                  appIsHidden: w.appIsHidden)
            switch activity {
            case .active:
                guard WindowActivity.canResume(suspendedAt: suspendedAt[id], now: now) else { continue }
                desktop.resume(id)
                if !desktop.isSuspended(id) { suspendedAt.removeValue(forKey: id) }
            case .suspended(let reason):
                suspendWindow(id, reason: reason)
            }
        }
    }

    private func write(_ placements: [Placement], reconcile: Bool = true, retryOnFailure: Bool) {
        // 用户正在拖窗口时不能写回：布局跟用户抢，窗口会被拽回原位。
        guard !suppressLayoutWrites else { return }
        var widthChanged = false
        let focusedID = tracker.focusedWindow().flatMap { id(for: $0.element) }
        for p in placements {
            guard let w = windows[p.window] else { continue }
            // 每次真正写入前核对系统焦点，不能用模型中可能过时的 focusedCentered。
            // 居中模式不需要连带调整后台窗口；对话框/浮动窗口获得焦点时也不碰它们。
            guard desktop.shouldApplyLayout(to: p.window, systemFocusedWindow: focusedID),
                  !w.isMinimized, !w.appIsHidden, !w.isFullScreen else { continue }
            // AX 查询期间用户仍可能切到别处；写入居中窗口前再确认一次。
            // 混合模式的居中浮层是常驻的一层，里面的窗口都要摆好，不等焦点。
            if desktop.isCentered(p.window), !desktop.centersAllWindows,
               tracker.focusedWindow()?.same(as: w.element) != true { continue }
            guard w.applyFrame(p.frame.cgRect) else {
                if retryOnFailure { scheduleLayoutRetry() }
                continue
            }
            if reconcile, let actual = w.size,
               desktop.reconcileWidth(for: p.window, actual: actual.width) { widthChanged = true }
        }
        if widthChanged { write(desktop.layout(), reconcile: false, retryOnFailure: retryOnFailure) }
    }

    /// 只对用户主动切到的那个窗口做焦点（raise + 激活 App）。
    /// 最小化 / 隐藏的窗口不碰：激活它们会把它们叫回前台。
    private func focusCurrentWindow() {
        guard let id = desktop.focusedCentered ?? strip.focusedWindow else { return }
        guard let w = windows[id], !desktop.isSuspended(id), !w.isMinimized,
              !w.appIsHidden, !w.isFullScreen else { return }
        noteFocus(id)
        w.focus()
        // 居中窗口在系统确认它获得焦点后才可写入，补查一次以防 AX 通知没有送达。
        if desktop.isCentered(id) { tracker.recheckFocus(of: w.pid) }
    }

    private func notify() {
        let short: String, detail: String
        switch modes.mode {
        case .centered:
            let count = desktop.centered.count
            short = count > 1 ? "居中\(count)" : "居中"
            detail = "居中模式 · \(count) 个窗口叠在屏幕正中"
        case .mixed:
            let pairCount = pair.slots.compactMap { $0 }.count
            short = "混合"
            detail = "混合模式 · 双窗 \(pairCount)/2 · 居中浮层 \(desktop.centered.count) 个窗口"
        case .tiling:
            if isPairActive {
                short = "双窗"
                detail = "双窗平铺 · 当前替换\(pair.selected == 0 ? "左" : "右")侧窗口"
            } else if desktop.focusedCentered != nil {
                short = "总是居中"
                detail = "平铺模式 · 焦点窗口总是居中"
            } else {
                short = "平铺 \(strip.positionLabel)"
                detail = "滚动平铺 · \(strip.columns.count) 个窗口"
            }
        }
        let bundle = focusedBundleID()
        let width = bundle.map { modes.width(for: $0) } ?? .defaultWidth
        onStateChange?(StatusState(short: short, detail: detail, paused: paused, isPairActive: isPairActive,
                                  centeredWidth: width,
                                  centeredWidthAppName: bundle.map { displayName(for: $0) },
                                  widthShortcut: widthShortcut,
                                  pairWidthShortcut: pairWidthShortcut,
                                  focusedBundleID: bundle,
                                  pairWidthLeft: modes.pairWidth(for: 0),
                                  pairWidthRight: modes.pairWidth(for: 1)))
    }

    @discardableResult
    private func adopt(_ window: AXWindow, focus: Bool, ignoringMinimized: Bool = false) -> Bool {
        guard !floating.contains(where: { $0.same(as: window.element) }) else { return false }
        // 之前被停用（最小化 / App 隐藏）的窗口：确认它真的回来了，
        // 再放回原来的屏，列宽沿用停用前那一档。
        if let known = id(for: window.element), desktop.isSuspended(known) {
            guard window.canTile(ignoringMinimized: ignoringMinimized) else { return false }
            desktop.resume(known, focus: focus)
            if focus { noteFocus(known) }
            suspendedAt.removeValue(forKey: known)
            refreshPolicy()
            return true
        }
        guard window.canTile(ignoringMinimized: ignoringMinimized) else { return false }
        let id = register(window)
        guard desktop.displayID(for: id) == nil else { return false }
        desktop.insert(id, on: displayID(for: window), focus: focus)
        if focus { noteFocus(id) }
        refreshPolicy()
        return true
    }

    private func identity(for window: AXWindow) -> WindowIdentity? {
        guard let bundleID = NSRunningApplication(processIdentifier: window.pid)?.bundleIdentifier,
              let title = window.title else { return nil }
        return WindowIdentity(bundleID: bundleID, title: title)
    }

    private func scheduleSave() {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            self?.saveSession()
        }
    }

    private func saveSession() {
        let identities = windows.compactMapValues { identity(for: $0) }
        sessionStore.save(Session.capture(desktop, identities: identities))
    }

    private func displayID(for window: AXWindow) -> String? {
        guard let f = window.frame else { return desktop.activeID }
        return desktop.displayID(for: Rect(x: f.minX, y: f.minY, width: f.width, height: f.height))
    }

    // MARK: - AXUIElement ↔ WindowID

    /// M0 用 CFEqual 线性查找，避免依赖私有 API `_AXUIElementGetWindow` 拿 CGWindowID。
    private func id(for element: AXUIElement) -> WindowID? {
        windows.first { CFEqual($0.value.element, element) }?.key
    }

    private func register(_ w: AXWindow) -> WindowID {
        if let existing = id(for: w.element) { return existing }
        let id = WindowID(nextID); nextID += 1
        windows[id] = w
        if originalFrames[id] == nil, let f = w.frame { originalFrames[id] = f }
        // 关窗通知（kAXUIElementDestroyedNotification）要挂在窗口元素本身上。
        tracker.watch(window: w)
        return id
    }

    private func unregister(_ id: WindowID, keepWatching: Bool = false) {
        if !keepWatching, let w = windows[id] { tracker.unwatch(window: w) }
        removeFromPair(id)
        windows.removeValue(forKey: id)
        originalFrames.removeValue(forKey: id)
        suspendedAt.removeValue(forKey: id)
        desktop.forget(id)
    }

    private func removeFromPair(_ id: WindowID) {
        pair.remove(id)
    }
}
#endif
