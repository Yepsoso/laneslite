import Foundation

/// 全局的窗口摆放模式。
public enum LayoutMode: String, CaseIterable, Sendable {
    /// 所有窗口都居中浮在屏幕正中，彼此重叠，不进平铺条带。
    case centered
    /// 窗口进入横向滚动条带；某屏只剩一个窗口时该窗口居中。
    case tiling

    public var displayName: String {
        switch self {
        case .centered: return "居中"
        case .tiling: return "平铺"
        }
    }
}

/// 用户的选择：全局模式 + 「总是居中」的 App 名单 + 每个 App 的居中宽度档位。
/// 这里只负责存取，不碰任何窗口；名单和宽度都按 bundleID 存，和具体进程无关。
public struct WindowModes: Equatable, Sendable {
    /// 全局模式。缺省或无法识别的值一律回落到居中。
    public var mode: LayoutMode
    /// 名单里的 App 在平铺模式下也居中浮在最上层，不进条带。
    public var apps: Set<String>
    /// 每个 App（bundleID）记住自己用哪一档居中宽度。没记过的用默认档（中）。
    public var widths: [String: CenteredWidth]

    public static let modeKey = "layoutMode"
    public static let appsKey = "alwaysCenteredBundleIDs"
    public static let widthsKey = "centeredWidthsByBundleID"

    public init(mode: LayoutMode = .centered, apps: Set<String> = [], widths: [String: CenteredWidth] = [:]) {
        self.mode = mode
        self.apps = apps
        self.widths = widths
    }

    /// 从 UserDefaults 读回设置；未知模式、脏数据都安全回落到默认值。
    public init(defaults: UserDefaults) {
        mode = defaults.string(forKey: Self.modeKey).flatMap(LayoutMode.init(rawValue:)) ?? .centered
        apps = Set((defaults.stringArray(forKey: Self.appsKey) ?? []).filter { !$0.isEmpty })
        widths = Self.decodeWidths(defaults)
    }

    /// 宽度存成 bundleID → 档位名（"narrow"/"medium"/"wide"）；认不出来的条目丢掉。
    private static func decodeWidths(_ defaults: UserDefaults) -> [String: CenteredWidth] {
        guard let raw = defaults.dictionary(forKey: widthsKey) else { return [:] }
        var out: [String: CenteredWidth] = [:]
        for (bundleID, value) in raw {
            guard !bundleID.isEmpty, let text = value as? String,
                  let width = CenteredWidth(rawValue: text) else { continue }
            out[bundleID] = width
        }
        return out
    }

    /// 再按一次同样的 App 就取消标记。
    public mutating func toggle(app: String) {
        guard !app.isEmpty else { return }
        if !apps.insert(app).inserted { apps.remove(app) }
    }

    public mutating func remove(app: String) { apps.remove(app) }

    public func isAlwaysCentered(_ app: String) -> Bool { apps.contains(app) }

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

    public func save(to defaults: UserDefaults) {
        defaults.set(mode.rawValue, forKey: Self.modeKey)
        defaults.set(apps.sorted(), forKey: Self.appsKey)
        defaults.set(widths.mapValues(\.rawValue), forKey: Self.widthsKey)
    }
}
