import Foundation

/// 全局的窗口摆放模式。
public enum LayoutMode: String, CaseIterable, Sendable {
    /// 所有窗口都居中浮在屏幕正中，彼此重叠，不进平铺条带。
    case centered
    /// 窗口进入横向滚动条带；某屏只剩一个窗口时该窗口居中。
    case tiling
    /// 双窗层和居中层并存：指定「双窗左 / 双窗右」的 App 固定在左右两槽，
    /// 其余窗口全部居中浮在最上层。没有滚动条带。
    case mixed

    public var displayName: String {
        switch self {
        case .centered: return "居中"
        case .tiling: return "平铺"
        case .mixed: return "混合"
        }
    }
}

/// 单个 App 的摆放规则。
public enum WindowRule: String, CaseIterable, Sendable {
    /// 跟着滚动条带走。
    case tiling
    /// 居中浮在最上层。
    case centered
    /// 固定在双窗的左槽（混合模式下生效）。
    case pairLeft
    /// 固定在双窗的右槽（混合模式下生效）。
    case pairRight

    public var displayName: String {
        switch self {
        case .tiling: return "平铺"
        case .centered: return "居中"
        case .pairLeft: return "双窗左"
        case .pairRight: return "双窗右"
        }
    }

    /// 双窗左 / 双窗右对应的槽位下标（0 = 左，1 = 右）；不是双窗规则时是 nil。
    public var pairSlot: Int? {
        switch self {
        case .pairLeft: return 0
        case .pairRight: return 1
        case .tiling, .centered: return nil
        }
    }
}

/// 用户的选择：全局模式 + 每个 App 的摆放规则 + 居中宽度 + 双窗宽度。
/// 这里只负责存取，不碰任何窗口；规则和宽度都按 bundleID 存，和具体进程无关。
public struct WindowModes: Equatable, Sendable {
    /// 全局模式。缺省或无法识别的值一律回落到居中。
    public var mode: LayoutMode
    /// bundleID → 摆放规则。没设置过的 App 跟着全局模式走。
    public var rules: [String: WindowRule]
    /// 每个 App（bundleID）记住自己用哪一档居中宽度。没记过的用默认档（中）。
    public var widths: [String: CenteredWidth]
    /// 双窗左右两侧各记各的一档宽度（键是「左」「右」）。没记过的用默认档（中）。
    public var pairWidths: [String: CenteredWidth]

    public static let modeKey = "layoutMode"
    public static let rulesKey = "windowRulesByBundleID"
    public static let widthsKey = "centeredWidthsByBundleID"
    public static let pairWidthsKey = "pairWidthsBySide"
    public static let leftSideKey = "left"
    public static let rightSideKey = "right"
    /// 老版本用的「总是居中的 App」名单，读到时迁移成居中规则。
    static let legacyCenteredKey = "alwaysCenteredBundleIDs"

    /// 切到混合模式时双窗两侧的默认宽度：窄（1/3 屏宽），中间好给居中浮层留位置。
    public static let defaultPairWidth: CenteredWidth = .narrow

    public init(mode: LayoutMode = .centered, rules: [String: WindowRule] = [:],
                widths: [String: CenteredWidth] = [:], pairWidths: [String: CenteredWidth] = [:]) {
        self.mode = mode
        self.rules = rules
        self.widths = widths
        self.pairWidths = pairWidths
    }

    /// 从 UserDefaults 读回设置；未知模式、脏数据都安全回落到默认值。
    public init(defaults: UserDefaults) {
        mode = defaults.string(forKey: Self.modeKey).flatMap(LayoutMode.init(rawValue:)) ?? .centered
        rules = Self.decodeRules(defaults)
        widths = Self.decodeWidths(defaults, key: Self.widthsKey)
        pairWidths = Self.decodeWidths(defaults, key: Self.pairWidthsKey)
    }

    /// 规则存成 bundleID → 规则名；认不出来的条目丢掉。
    /// 还没写过规则的老用户：把旧的「总是居中的 App」名单迁移成居中规则。
    private static func decodeRules(_ defaults: UserDefaults) -> [String: WindowRule] {
        if let raw = defaults.dictionary(forKey: rulesKey) {
            var out: [String: WindowRule] = [:]
            for (bundleID, value) in raw {
                guard !bundleID.isEmpty, let text = value as? String,
                      let rule = WindowRule(rawValue: text) else { continue }
                out[bundleID] = rule
            }
            return out
        }
        var out: [String: WindowRule] = [:]
        for bundleID in defaults.stringArray(forKey: legacyCenteredKey) ?? [] where !bundleID.isEmpty {
            out[bundleID] = .centered
        }
        return out
    }

    /// 宽度存成 bundleID → 档位名（"narrow"/"medium"/"wide"）；认不出来的条目丢掉。
    private static func decodeWidths(_ defaults: UserDefaults, key: String) -> [String: CenteredWidth] {
        guard let raw = defaults.dictionary(forKey: key) else { return [:] }
        var out: [String: CenteredWidth] = [:]
        for (bundleID, value) in raw {
            guard !bundleID.isEmpty, let text = value as? String,
                  let width = CenteredWidth(rawValue: text) else { continue }
            out[bundleID] = width
        }
        return out
    }

    // MARK: - 模式

    /// 切换全局模式。切到混合模式时，两侧还没设过宽度就先按窄（1/3 屏宽）起步，
    /// 中间那条缝留给居中浮层；用户自己调过的宽度不动。
    public mutating func setMode(_ mode: LayoutMode) {
        self.mode = mode
        guard mode == .mixed else { return }
        for side in [0, 1] where pairWidths[Self.sideKey(side)] == nil {
            pairWidths[Self.sideKey(side)] = Self.defaultPairWidth
        }
    }

    // MARK: - 规则

    /// 这个 App 的规则；没设置过就是 nil（跟着全局模式走）。
    public func rule(for app: String) -> WindowRule? {
        guard !app.isEmpty else { return nil }
        return rules[app]
    }

    public mutating func setRule(_ rule: WindowRule, for app: String) {
        guard !app.isEmpty else { return }
        rules[app] = rule
    }

    public mutating func removeRule(for app: String) { rules.removeValue(forKey: app) }

    /// 再按一次同样的规则就取消标记。
    public mutating func toggleRule(_ rule: WindowRule, for app: String) {
        guard !app.isEmpty else { return }
        if rules[app] == rule { rules.removeValue(forKey: app) } else { rules[app] = rule }
    }

    /// ⌃⌥C：在「总是居中」和「跟着模式走」之间切换。
    public mutating func toggleCentered(for app: String) {
        toggleRule(.centered, for: app)
    }

    /// 这个 App 是否被标成总是居中。
    public func isAlwaysCentered(_ app: String) -> Bool { rules[app] == .centered }

    /// 被指定过规则的 App（按 bundleID 排序）。
    public var markedApps: [String] { rules.keys.sorted() }

    // MARK: - 宽度

    /// 这个 App 用的居中宽度；没设置过就是默认档（中）。
    public func width(for app: String) -> CenteredWidth {
        guard !app.isEmpty else { return .defaultWidth }
        return widths[app] ?? .defaultWidth
    }

    /// 记住这个 App 用哪一档。
    public mutating func setWidth(_ width: CenteredWidth, for app: String) {
        guard !app.isEmpty else { return }
        widths[app] = width
    }

    /// 在窄 → 中 → 宽之间循环，返回切换后的档位。
    @discardableResult
    public mutating func cycleWidth(for app: String) -> CenteredWidth {
        let next = width(for: app).next
        setWidth(next, for: app)
        return next
    }

    /// 某一侧用的双窗宽度（0 = 左，1 = 右）；没设置过就是默认档（中）。
    public func pairWidth(for side: Int) -> CenteredWidth {
        pairWidths[Self.sideKey(side)] ?? .defaultWidth
    }

    /// 记住某一侧用哪一档双窗宽度。
    public mutating func setPairWidth(_ width: CenteredWidth, for side: Int) {
        pairWidths[Self.sideKey(side)] = width
    }

    /// 在窄 → 中 → 宽之间循环某一侧的双窗宽度，返回切换后的档位。
    @discardableResult
    public mutating func cyclePairWidth(for side: Int) -> CenteredWidth {
        let next = pairWidth(for: side).next
        setPairWidth(next, for: side)
        return next
    }

    private static func sideKey(_ side: Int) -> String { side == 0 ? leftSideKey : rightSideKey }

    public func save(to defaults: UserDefaults) {
        defaults.set(mode.rawValue, forKey: Self.modeKey)
        defaults.set(rules.mapValues(\.rawValue), forKey: Self.rulesKey)
        defaults.set(widths.mapValues(\.rawValue), forKey: Self.widthsKey)
        defaults.set(pairWidths.mapValues(\.rawValue), forKey: Self.pairWidthsKey)
    }
}
