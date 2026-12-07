/// 居中宽度的三档：窄 / 中 / 宽。
///
/// 比例相对「可用屏宽」（viewport 宽度）：窄 1/2、中 3/4、宽 9/10；
/// 高度一律铺满可用区。比例本身是配置常量（见 `StripConfig`）。
/// 每个 App（按 bundleID）各记各的一档，存 `UserDefaults`，重启后保留。
public enum CenteredWidth: String, CaseIterable, Sendable {
    /// 窄：可用屏宽的一半。
    case narrow
    /// 中：可用屏宽的四分之三（默认档）。
    case medium
    /// 宽：可用屏宽的九成。
    case wide

    /// 默认档位：没设置过的 App 都用它。
    public static let defaultWidth: CenteredWidth = .medium

    /// 这一档占可用屏宽的比例。
    public var ratio: Double {
        switch self {
        case .narrow: return StripConfig.centeredWidthRatioNarrow
        case .medium: return StripConfig.centeredWidthRatioMedium
        case .wide: return StripConfig.centeredWidthRatioWide
        }
    }

    /// 同一档在双窗里占可用屏宽的比例：窄 1/3、中 1/2、宽 2/3。
    public var pairRatio: Double {
        switch self {
        case .narrow: return StripConfig.pairWidthRatioNarrow
        case .medium: return StripConfig.pairWidthRatioMedium
        case .wide: return StripConfig.pairWidthRatioWide
        }
    }

    /// 菜单里显示的名字。
    public var displayName: String {
        switch self {
        case .narrow: return "窄"
        case .medium: return "中"
        case .wide: return "宽"
        }
    }

    /// 循环顺序：窄 → 中 → 宽 → 窄。
    public var next: CenteredWidth {
        let all = CenteredWidth.allCases
        guard let index = all.firstIndex(of: self) else { return .defaultWidth }
        return all[(index + 1) % all.count]
    }
}
