#if os(macOS)
import AppKit
import Carbon.HIToolbox

/// 用 Carbon 的 RegisterEventHotKey 注册全局快捷键。
/// 优点：公开 API、不需要额外权限（不像 CGEventTap 需要辅助功能/输入监控）。
final class HotKeyCenter {
    struct Binding {
        let keyCode: Int
        let modifiers: Int     // Carbon 修饰键：controlKey | optionKey | shiftKey | cmdKey
        let action: () -> Void
    }

    private var bindings: [UInt32: Binding] = [:]
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var nextID: UInt32 = 1
    private static let signature: OSType = 0x4C_4E_4C_54   // 'LNLT'

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), hotKeyCallback, 1, &spec,
                            Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    deinit {
        unregisterAll()
        if let handler { RemoveEventHandler(handler) }
    }

    /// 注册失败（多半是被别的 App 占了）时返回 false，调用方可以提示用户。
    @discardableResult
    func register(keyCode: Int, modifiers: Int, action: @escaping () -> Void) -> Bool {
        let id = nextID; nextID += 1
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hkID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            NSLog("LanesLite: 快捷键注册失败 keyCode=\(keyCode) mods=\(modifiers) status=\(status)")
            return false
        }
        refs.append(ref)
        bindings[id] = Binding(keyCode: keyCode, modifiers: modifiers, action: action)
        return true
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        bindings.removeAll()
    }

    fileprivate func fire(id: UInt32) { bindings[id]?.action() }
}

private func hotKeyCallback(_ next: EventHandlerCallRef?, _ event: EventRef?,
                            _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hkID = EventHotKeyID()
    let err = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                nil, MemoryLayout<EventHotKeyID>.size, nil, &hkID)
    guard err == noErr else { return err }
    let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
    center.fire(id: hkID.id)
    return noErr
}

/// M0 默认快捷键（全部以 ⌃⌥ 开头，留出单独 ⌥ 给输入重音字符/按词跳转）。
enum DefaultKeymap {
    static let ctrlOpt = controlKey | optionKey

    /// 「循环当前 App 居中宽度」的候选键：⌃⌥W 优先。
    /// 全局快捷键可能被别的 App 先注册掉，注册失败就依次退到备用键，
    /// 菜单里显示实际生效的那一个（备用键都没抢到时这项功能不可用）。
    static let centeredWidthCandidates: [(keyCode: Int, label: String)] = [
        (kVK_ANSI_W, "⌃⌥W"),
        (kVK_ANSI_E, "⌃⌥E"),
        (kVK_ANSI_Y, "⌃⌥Y"),
        (kVK_ANSI_N, "⌃⌥N"),
    ]

    /// 「循环双窗宽度」的候选键：⌃⌥V 优先，被占用时退到备用键。
    static let pairWidthCandidates: [(keyCode: Int, label: String)] = [
        (kVK_ANSI_V, "⌃⌥V"),
        (kVK_ANSI_B, "⌃⌥B"),
        (kVK_ANSI_U, "⌃⌥U"),
    ]

    /// 注册全部默认快捷键。
    /// - Returns: 实际生效的两个宽度快捷键显示名；候选键一个都没注册上时是 nil。
    @discardableResult
    static func install(on center: HotKeyCenter, controller: StripController) -> (width: String?, pairWidth: String?) {
        let c = controller
        let co = ctrlOpt
        let cos = ctrlOpt | shiftKey
        let coc = ctrlOpt | cmdKey

        // 切焦点（方向键 + Vim 键）
        center.register(keyCode: kVK_LeftArrow, modifiers: co) { [weak c] in c?.perform(.focusLeft) }
        center.register(keyCode: kVK_RightArrow, modifiers: co) { [weak c] in c?.perform(.focusRight) }
        center.register(keyCode: kVK_ANSI_H, modifiers: co) { [weak c] in c?.perform(.focusLeft) }
        center.register(keyCode: kVK_ANSI_L, modifiers: co) { [weak c] in c?.perform(.focusRight) }
        center.register(keyCode: kVK_LeftArrow, modifiers: coc) { [weak c] in c?.perform(.focusFirst) }
        center.register(keyCode: kVK_RightArrow, modifiers: coc) { [weak c] in c?.perform(.focusLast) }

        // 挪窗口
        center.register(keyCode: kVK_LeftArrow, modifiers: cos) { [weak c] in c?.perform(.moveLeft) }
        center.register(keyCode: kVK_RightArrow, modifiers: cos) { [weak c] in c?.perform(.moveRight) }
        center.register(keyCode: kVK_ANSI_H, modifiers: cos) { [weak c] in c?.perform(.moveLeft) }
        center.register(keyCode: kVK_ANSI_L, modifiers: cos) { [weak c] in c?.perform(.moveRight) }

        center.register(keyCode: kVK_UpArrow, modifiers: cos) { [weak c] in c?.perform(.screenPrevious) }
        center.register(keyCode: kVK_DownArrow, modifiers: cos) { [weak c] in c?.perform(.screenNext) }

        // 宽度 / 居中 / 浮动 / 暂停
        // ⌃⌥C 让给「当前 App 总是居中」；原来的「焦点列居中」挪到 ⌃⌥⇧C。
        center.register(keyCode: kVK_ANSI_R, modifiers: co) { [weak c] in c?.perform(.cycleWidth) }
        center.register(keyCode: kVK_ANSI_C, modifiers: cos) { [weak c] in c?.perform(.center) }
        center.register(keyCode: kVK_ANSI_C, modifiers: co) { [weak c] in c?.perform(.toggleAlwaysCentered) }
        center.register(keyCode: kVK_ANSI_T, modifiers: co) { [weak c] in c?.perform(.toggleFloat) }
        center.register(keyCode: kVK_ANSI_Q, modifiers: co) { [weak c] in c?.togglePause() }
        // ⌃⌥M 切混合模式（双窗 + 居中浮层），再按一次回到平铺。
        center.register(keyCode: kVK_ANSI_M, modifiers: co) { [weak c] in c?.perform(.toggleMixed) }

        // 居中宽度：⌃⌥W 循环当前 App 的窄/中/宽，被占用时退到备用键。
        var widthLabel: String?
        for candidate in centeredWidthCandidates {
            let bound = center.register(keyCode: candidate.keyCode, modifiers: co) { [weak c] in
                c?.perform(.cycleCenteredWidth)
            }
            if bound { widthLabel = candidate.label; break }
        }
        // 双窗宽度：⌃⌥V 循环当前一侧的窄/中/宽，被占用时退到备用键。
        var pairLabel: String?
        for candidate in pairWidthCandidates {
            let bound = center.register(keyCode: candidate.keyCode, modifiers: co) { [weak c] in
                c?.perform(.cyclePairWidth)
            }
            if bound { pairLabel = candidate.label; break }
        }
        return (widthLabel, pairLabel)
    }
}
#endif
