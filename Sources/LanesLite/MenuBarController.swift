#if os(macOS)
import AppKit
import StripCore

/// 菜单栏图标：显示当前状态，提供暂停、模式切换、窗口规则、双窗宽度、居中宽度、权限入口、退出。
final class MenuBarController: NSObject, NSMenuDelegate {
    var tileCandidates: (() -> [(WindowID, String)])?
    var onSelectTile: ((WindowID, Int) -> Void)?
    /// 给某个 App 定规则；rule 为 nil 表示清掉规则（跟着全局模式走）。
    var onSetRule: ((String, WindowRule?) -> Void)?
    /// 双窗某一侧的宽度档位（0 = 左，1 = 右）。
    var onSetPairWidth: ((Int, CenteredWidth) -> Void)?
    private var isPairActive = false
    private var focusedBundleID: String?
    /// 最近一次拿到的规则表和 App 名字回调：焦点换人时用来重建「窗口规则」子菜单。
    private var currentModes: WindowModes?
    private var nameForBundle: ((String) -> String)?
    private let pairItem = NSMenuItem(title: "选择平铺窗口", action: nil, keyEquivalent: "")

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        let choices = tileCandidates?() ?? []
        let pairMenu = NSMenu()
        if isPairActive {
            let exit = NSMenuItem(title: "退出双窗，回到滚动平铺", action: #selector(exitPair), keyEquivalent: "")
            exit.target = self
            pairMenu.addItem(exit)
            pairMenu.addItem(.separator())
        }
        for slot in 0...1 {
            let side = NSMenuItem(title: slot == 0 ? "左侧窗口" : "右侧窗口", action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            for (id, title) in choices {
                let entry = NSMenuItem(title: title, action: #selector(selectTile(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = (id, slot)
                submenu.addItem(entry)
            }
            side.submenu = submenu
            pairMenu.addItem(side)
        }
        pairItem.submenu = pairMenu
    }

    @objc private func selectTile(_ sender: NSMenuItem) {
        guard let (id, slot) = sender.representedObject as? (WindowID, Int) else { return }
        onSelectTile?(id, slot)
    }

    @objc private func exitPair() {
        // setMode(.tiling) 会清空双窗槽位，回到滚动条带。
        onSetMode?(.tiling)
    }

    var onTogglePause: (() -> Void)?
    /// 切换全局模式（居中 / 平铺 / 混合）。
    var onSetMode: ((LayoutMode) -> Void)?
    /// 给当前 App 选一档居中宽度（窄 / 中 / 宽）。
    var onSetCenteredWidth: ((CenteredWidth) -> Void)?
    var onRetile: (() -> Void)?
    var onQuit: (() -> Void)?

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()

    /// 菜单栏图标所在的 status item：tooltip 守卫要靠它判断鼠标是否停在图标上。
    var statusItem: NSStatusItem { item }
    private let stateItem = NSMenuItem(title: "启动中…", action: nil, keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "暂停 (⌃⌥Q)", action: #selector(togglePause), keyEquivalent: "")
    private let modeItem = NSMenuItem(title: "窗口模式", action: nil, keyEquivalent: "")
    private let centeredModeItem = NSMenuItem(title: "居中", action: #selector(setCenteredMode), keyEquivalent: "")
    private let tilingModeItem = NSMenuItem(title: "平铺", action: #selector(setTilingMode), keyEquivalent: "")
    private let mixedModeItem = NSMenuItem(title: "混合", action: #selector(setMixedMode), keyEquivalent: "")
    private let rulesItem = NSMenuItem(title: "窗口规则", action: nil, keyEquivalent: "")
    private let pairWidthItem = NSMenuItem(title: "双窗宽度", action: nil, keyEquivalent: "")
    private let leftPairWidthItem = NSMenuItem(title: "左窗宽度", action: nil, keyEquivalent: "")
    private let rightPairWidthItem = NSMenuItem(title: "右窗宽度", action: nil, keyEquivalent: "")
    private let leftNarrowPairItem = NSMenuItem(title: "窄（1/3 屏宽）", action: #selector(setLeftNarrowPair), keyEquivalent: "")
    private let leftMediumPairItem = NSMenuItem(title: "中（1/2 屏宽）", action: #selector(setLeftMediumPair), keyEquivalent: "")
    private let leftWidePairItem = NSMenuItem(title: "宽（2/3 屏宽）", action: #selector(setLeftWidePair), keyEquivalent: "")
    private let rightNarrowPairItem = NSMenuItem(title: "窄（1/3 屏宽）", action: #selector(setRightNarrowPair), keyEquivalent: "")
    private let rightMediumPairItem = NSMenuItem(title: "中（1/2 屏宽）", action: #selector(setRightMediumPair), keyEquivalent: "")
    private let rightWidePairItem = NSMenuItem(title: "宽（2/3 屏宽）", action: #selector(setRightWidePair), keyEquivalent: "")
    private let widthItem = NSMenuItem(title: "当前 App 居中宽度", action: nil, keyEquivalent: "")
    private let narrowItem = NSMenuItem(title: "\(CenteredWidth.narrow.displayName)（1/2 屏宽）", action: #selector(setNarrow), keyEquivalent: "")
    private let mediumItem = NSMenuItem(title: "\(CenteredWidth.medium.displayName)（3/4 屏宽）", action: #selector(setMedium), keyEquivalent: "")
    private let wideItem = NSMenuItem(title: "\(CenteredWidth.wide.displayName)（9/10 屏宽）", action: #selector(setWide), keyEquivalent: "")
    private var warningItems: [NSMenuItem] = []

    override init() {
        super.init()
        item.button?.title = "▥ –"
        item.button?.toolTip = "LanesLite"
        // 菜单项的可用状态自己管，不让 AppKit 按 action 自动判断（子菜单入口要一直能点开）。
        menu.autoenablesItems = false
        menu.delegate = self

        stateItem.isEnabled = false
        menu.addItem(stateItem)
        menu.addItem(.separator())
        pauseItem.target = self
        menu.addItem(pauseItem)

        // 模式三选一：三个菜单项共用一个状态，勾选的那个就是当前模式。
        let modeMenu = NSMenu()
        centeredModeItem.target = self
        tilingModeItem.target = self
        mixedModeItem.target = self
        centeredModeItem.state = .on
        modeMenu.addItem(centeredModeItem)
        modeMenu.addItem(tilingModeItem)
        modeMenu.addItem(mixedModeItem)
        modeItem.submenu = modeMenu
        menu.addItem(modeItem)

        rulesItem.submenu = NSMenu()
        menu.addItem(rulesItem)

        // 双窗左右两侧各三档宽度。
        let pairWidthMenu = NSMenu()
        let leftMenu = NSMenu()
        for item in [leftNarrowPairItem, leftMediumPairItem, leftWidePairItem] { item.target = self }
        leftMediumPairItem.state = .on
        leftMenu.addItem(leftNarrowPairItem)
        leftMenu.addItem(leftMediumPairItem)
        leftMenu.addItem(leftWidePairItem)
        leftPairWidthItem.submenu = leftMenu
        let rightMenu = NSMenu()
        for item in [rightNarrowPairItem, rightMediumPairItem, rightWidePairItem] { item.target = self }
        rightMediumPairItem.state = .on
        rightMenu.addItem(rightNarrowPairItem)
        rightMenu.addItem(rightMediumPairItem)
        rightMenu.addItem(rightWidePairItem)
        rightPairWidthItem.submenu = rightMenu
        pairWidthMenu.addItem(leftPairWidthItem)
        pairWidthMenu.addItem(rightPairWidthItem)
        pairWidthItem.submenu = pairWidthMenu
        menu.addItem(pairWidthItem)

        menu.addItem(pairItem)

        // 居中宽度三选一：窄 / 中 / 宽，勾选的是当前 App 用的那档。
        let widthMenu = NSMenu()
        narrowItem.target = self
        mediumItem.target = self
        wideItem.target = self
        mediumItem.state = .on
        widthMenu.addItem(narrowItem)
        widthMenu.addItem(mediumItem)
        widthMenu.addItem(wideItem)
        widthItem.submenu = widthMenu
        menu.addItem(widthItem)

        let retile = NSMenuItem(title: "重新平铺", action: #selector(retile), keyEquivalent: "")
        retile.target = self
        menu.addItem(retile)
        let perm = NSMenuItem(title: "打开辅助功能设置…", action: #selector(openAX), keyEquivalent: "")
        perm.target = self
        menu.addItem(perm)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出并还原窗口", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        item.menu = menu
    }

    func showNeedsPermission() {
        item.button?.title = "▥ !"
        stateItem.title = "需要辅助功能权限：请在系统设置里打开 LanesLite"
    }

    func update(_ state: StripController.StatusState) {
        item.button?.title = state.paused ? "▥ ⏸" : "▥ \(state.short)"
        stateItem.title = state.paused ? "已暂停（\(state.detail)）" : state.detail
        pauseItem.title = state.paused ? "继续 (⌃⌥Q)" : "暂停 (⌃⌥Q)"
        isPairActive = state.isPairActive
        let focusChanged = state.focusedBundleID != focusedBundleID
        focusedBundleID = state.focusedBundleID
        pairItem.title = state.isPairActive ? "双窗平铺" : "选择平铺窗口"
        updateWidth(state.centeredWidth, appName: state.centeredWidthAppName, shortcut: state.widthShortcut)
        updatePairWidth(left: state.pairWidthLeft, right: state.pairWidthRight, shortcut: state.pairWidthShortcut)
        // 焦点换了 App，「窗口规则」里的「当前 App」那一行也要跟着换。
        if focusChanged { rebuildRulesMenu() }
    }

    /// 刷新「当前 App 居中宽度」子菜单：勾选当前档位，标题里带上 App 名和实际生效的快捷键。
    private func updateWidth(_ width: CenteredWidth, appName: String?, shortcut: String?) {
        narrowItem.state = width == .narrow ? .on : .off
        mediumItem.state = width == .medium ? .on : .off
        wideItem.state = width == .wide ? .on : .off
        // 没有焦点 App 时选不了档位（三档都禁掉）。
        narrowItem.isEnabled = appName != nil
        mediumItem.isEnabled = appName != nil
        wideItem.isEnabled = appName != nil
        var title = "当前 App 居中宽度"
        if let appName { title += "（\(appName)）" }
        if let shortcut { title += " \(shortcut)" }
        widthItem.title = title
    }

    /// 刷新双窗左右两侧的宽度勾选状态。
    private func updatePairWidth(left: CenteredWidth, right: CenteredWidth, shortcut: String?) {
        leftNarrowPairItem.state = left == .narrow ? .on : .off
        leftMediumPairItem.state = left == .medium ? .on : .off
        leftWidePairItem.state = left == .wide ? .on : .off
        rightNarrowPairItem.state = right == .narrow ? .on : .off
        rightMediumPairItem.state = right == .medium ? .on : .off
        rightWidePairItem.state = right == .wide ? .on : .off
        var title = "双窗宽度"
        if let shortcut { title += " \(shortcut)" }
        pairWidthItem.title = title
    }

    /// 刷新模式单选状态和「窗口规则」子菜单。
    func updateModes(_ modes: WindowModes, nameFor: @escaping (String) -> String) {
        centeredModeItem.state = modes.mode == .centered ? .on : .off
        tilingModeItem.state = modes.mode == .tiling ? .on : .off
        mixedModeItem.state = modes.mode == .mixed ? .on : .off
        currentModes = modes
        nameForBundle = nameFor
        rebuildRulesMenu()
    }

    /// 重建「窗口规则」子菜单：焦点 App 那一行 + 所有定过规则的 App。
    private func rebuildRulesMenu() {
        guard let modes = currentModes else { return }
        let nameFor = nameForBundle ?? { $0 }
        let submenu = rulesItem.submenu ?? NSMenu()
        submenu.removeAllItems()
        // 焦点 App 已经在上面单独列了，列表里就不再重复一遍。
        let others = modes.markedApps.filter { $0 != focusedBundleID }
        if let bundleID = focusedBundleID {
            let entry = NSMenuItem(title: "当前 App：\(nameFor(bundleID))", action: nil, keyEquivalent: "")
            entry.submenu = ruleMenu(for: bundleID, current: modes.rule(for: bundleID))
            submenu.addItem(entry)
            if !others.isEmpty { submenu.addItem(.separator()) }
        }
        for bundleID in others {
            let entry = NSMenuItem(title: nameFor(bundleID), action: nil, keyEquivalent: "")
            entry.submenu = ruleMenu(for: bundleID, current: modes.rule(for: bundleID))
            submenu.addItem(entry)
        }
        if submenu.items.isEmpty {
            let empty = NSMenuItem(title: "（空）", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        }
        rulesItem.submenu = submenu
    }

    /// 一个 App 的规则子菜单：跟随全局模式 / 平铺 / 居中 / 双窗左 / 双窗右。
    /// 选「跟随全局模式」就是清掉规则。
    private func ruleMenu(for bundleID: String, current: WindowRule?) -> NSMenu {
        let submenu = NSMenu()
        let options: [(String, WindowRule?)] = [
            ("跟随全局模式", nil), ("平铺", .tiling), ("居中", .centered),
            ("双窗左", .pairLeft), ("双窗右", .pairRight),
        ]
        for (title, rule) in options {
            let item = NSMenuItem(title: title, action: #selector(setRule(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = (bundleID, rule?.rawValue ?? "")
            item.state = rule == current ? .on : .off
            submenu.addItem(item)
        }
        return submenu
    }

    func showWarnings(_ warnings: [String]) {
        warningItems.forEach { menu.removeItem($0) }
        warningItems = warnings.map {
            let i = NSMenuItem(title: "⚠️ " + $0, action: nil, keyEquivalent: "")
            i.isEnabled = false
            return i
        }
        for (n, i) in warningItems.enumerated() { menu.insertItem(i, at: 1 + n) }
    }

    @objc private func togglePause() { onTogglePause?() }
    @objc private func setCenteredMode() { onSetMode?(.centered) }
    @objc private func setTilingMode() { onSetMode?(.tiling) }
    @objc private func setMixedMode() { onSetMode?(.mixed) }
    @objc private func setNarrow() { onSetCenteredWidth?(.narrow) }
    @objc private func setMedium() { onSetCenteredWidth?(.medium) }
    @objc private func setWide() { onSetCenteredWidth?(.wide) }
    @objc private func setLeftNarrowPair() { onSetPairWidth?(0, .narrow) }
    @objc private func setLeftMediumPair() { onSetPairWidth?(0, .medium) }
    @objc private func setLeftWidePair() { onSetPairWidth?(0, .wide) }
    @objc private func setRightNarrowPair() { onSetPairWidth?(1, .narrow) }
    @objc private func setRightMediumPair() { onSetPairWidth?(1, .medium) }
    @objc private func setRightWidePair() { onSetPairWidth?(1, .wide) }
    @objc private func setRule(_ sender: NSMenuItem) {
        guard let (bundleID, raw) = sender.representedObject as? (String, String) else { return }
        onSetRule?(bundleID, raw.isEmpty ? nil : WindowRule(rawValue: raw))
    }
    @objc private func retile() { onRetile?() }
    @objc private func quit() { onQuit?() }
    @objc private func openAX() { AccessibilityPermission().openSettings() }
}
#endif
