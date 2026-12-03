#if os(macOS)
import AppKit
import StripCore

/// 菜单栏图标：显示当前状态，提供暂停、模式切换、居中宽度、「总是居中」名单、权限入口、退出。
final class MenuBarController: NSObject, NSMenuDelegate {
    var tileCandidates: (() -> [(WindowID, String)])?
    var onSelectTile: ((WindowID, Int) -> Void)?
    private var isPairActive = false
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
    /// 切换全局模式（居中 / 平铺）。
    var onSetMode: ((LayoutMode) -> Void)?
    /// 给当前 App 选一档居中宽度（窄 / 中 / 宽）。
    var onSetCenteredWidth: ((CenteredWidth) -> Void)?
    /// 从「总是居中」名单里移除一个 App（bundleID）。
    var onRemoveAlwaysCenteredApp: ((String) -> Void)?
    var onRetile: (() -> Void)?
    var onQuit: (() -> Void)?

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let stateItem = NSMenuItem(title: "启动中…", action: nil, keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "暂停 (⌃⌥Q)", action: #selector(togglePause), keyEquivalent: "")
    private let modeItem = NSMenuItem(title: "窗口模式", action: nil, keyEquivalent: "")
    private let centeredModeItem = NSMenuItem(title: "居中", action: #selector(setCenteredMode), keyEquivalent: "")
    private let tilingModeItem = NSMenuItem(title: "平铺", action: #selector(setTilingMode), keyEquivalent: "")
    private let widthItem = NSMenuItem(title: "当前 App 居中宽度", action: nil, keyEquivalent: "")
    private let narrowItem = NSMenuItem(title: "\(CenteredWidth.narrow.displayName)（1/2 屏宽）", action: #selector(setNarrow), keyEquivalent: "")
    private let mediumItem = NSMenuItem(title: "\(CenteredWidth.medium.displayName)（3/4 屏宽）", action: #selector(setMedium), keyEquivalent: "")
    private let wideItem = NSMenuItem(title: "\(CenteredWidth.wide.displayName)（9/10 屏宽）", action: #selector(setWide), keyEquivalent: "")
    private let alwaysCenteredItem = NSMenuItem(title: "总是居中的 App", action: nil, keyEquivalent: "")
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

        // 模式二选一：两个菜单项共用一个状态，勾选的那个就是当前模式。
        let modeMenu = NSMenu()
        centeredModeItem.target = self
        tilingModeItem.target = self
        centeredModeItem.state = .on
        modeMenu.addItem(centeredModeItem)
        modeMenu.addItem(tilingModeItem)
        modeItem.submenu = modeMenu
        menu.addItem(modeItem)
        menu.addItem(pairItem)

        alwaysCenteredItem.submenu = NSMenu()
        menu.addItem(alwaysCenteredItem)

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
        pairItem.title = state.isPairActive ? "双窗平铺" : "选择平铺窗口"
        updateWidth(state.centeredWidth, appName: state.centeredWidthAppName, shortcut: state.widthShortcut)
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

    /// 刷新模式单选状态和「总是居中」名单。
    func updateModes(_ modes: WindowModes, nameFor: (String) -> String) {
        centeredModeItem.state = modes.mode == .centered ? .on : .off
        tilingModeItem.state = modes.mode == .tiling ? .on : .off
        let submenu = alwaysCenteredItem.submenu ?? NSMenu()
        submenu.removeAllItems()
        if modes.apps.isEmpty {
            let empty = NSMenuItem(title: "（空）", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        } else {
            for bundleID in modes.apps.sorted() {
                let entry = NSMenuItem(title: nameFor(bundleID), action: nil, keyEquivalent: "")
                let remove = NSMenuItem(title: "移除", action: #selector(removeAlwaysCenteredApp(_:)), keyEquivalent: "")
                remove.target = self
                remove.representedObject = bundleID
                entry.submenu = NSMenu()
                entry.submenu?.addItem(remove)
                submenu.addItem(entry)
            }
        }
        alwaysCenteredItem.submenu = submenu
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
    @objc private func setNarrow() { onSetCenteredWidth?(.narrow) }
    @objc private func setMedium() { onSetCenteredWidth?(.medium) }
    @objc private func setWide() { onSetCenteredWidth?(.wide) }
    @objc private func removeAlwaysCenteredApp(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        onRemoveAlwaysCenteredApp?(bundleID)
    }
    @objc private func retile() { onRetile?() }
    @objc private func quit() { onQuit?() }
    @objc private func openAX() { AccessibilityPermission().openSettings() }
}
#endif
