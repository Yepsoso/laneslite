/// 列宽：按视口比例，或固定点数（例如 App 拒绝缩小时回读到的实际宽度）。
public enum ColumnWidth: Codable, Equatable, Sendable {
    /// 视口宽度的比例（已扣除间距：4 个 0.25 的列正好铺满一屏，同 niri 的定义）。
    case proportion(Double)
    /// 固定宽度（点）。
    case fixed(Double)
}

/// 切焦点时视口怎么滚（参考 niri 的 center-focused-column 选项）。
public enum CenterMode: Equatable, Sendable {
    /// 默认：只滚到“刚好看见”，屏外的列滑到左/右边缘。
    case never
    /// 焦点列总是居中。
    case always
    /// 每次切换都滚到焦点列中心，首尾允许露出空白。
    case alwaysIncludingEdges
    /// 焦点列和上一个焦点列放不进同一屏时才居中。
    case onOverflow
}

/// 屏外列怎么摆。macOS 不允许把窗口完全移出所有屏幕（见方案文档“屏外窗口”一节），
/// 所以只能“停靠”在屏幕边缘露出一条细边。
public struct ParkingStyle: Equatable, Sendable {
    /// 露在屏幕内的宽度（点）。PaperWM.spoon 的做法是贴边留一条边，AeroSpace 是藏到底角留 1px。
    public var sliver: Double
    public init(sliver: Double = 1) { self.sliver = sliver }
}

public struct StripConfig: Equatable, Sendable {
    /// 居中宽度的三档比例（相对可用屏宽）：窄 / 中 / 宽。
    /// 每个 App 各记各的一档，档位本身是常量，只切换比例不改规则。
    public static let centeredWidthRatioNarrow = 0.5
    public static let centeredWidthRatioMedium = 0.75
    public static let centeredWidthRatioWide = 0.9
    /// 默认档（中）的比例；没设置过宽度的 App 都用它。
    public static let centeredWidthRatio = centeredWidthRatioMedium
    /// 双窗两侧的宽度档（相对可用屏宽）：窄 1/3、中 1/2、宽 2/3。
    /// 左右两侧各记各的一档，两边加起来超屏宽时按比例缩。
    public static let pairWidthRatioNarrow = 1.0 / 3.0
    public static let pairWidthRatioMedium = 0.5
    public static let pairWidthRatioWide = 2.0 / 3.0
    /// 列与列之间、列与屏幕边缘之间的间距。
    public var gap: Double
    /// ⌃⌥R 循环的宽度预设。
    public var presetWidths: [Double]
    /// 新窗口默认宽度。默认 1/2 屏：两个新窗口正好并排铺满一屏（见方案文档 2.3）。
    /// 居中的窗口走 `CenteredWidth` 那三档比例，与这个列宽无关。
    public var defaultWidth: ColumnWidth
    /// 条带上只剩一个窗口时水平居中。由全局模式驱动：平铺模式为 true，居中模式用不到。
    public var centerSingleWindow: Bool
    public var centerMode: CenterMode
    public var parking: ParkingStyle
    /// 后台打开的窗口是否抢焦点（LanesMac 宣传“No focus stealing”）。
    public var focusNewWindows: Bool
    /// 列宽下限，防止调窄到不可用。
    public var minColumnWidth: Double

    public init(
        gap: Double = 8,
        presetWidths: [Double] = [1.0 / 3.0, 0.5, 2.0 / 3.0],
        defaultWidth: ColumnWidth = .proportion(0.5),
        centerMode: CenterMode = .never,
        centerSingleWindow: Bool = true,
        parking: ParkingStyle = ParkingStyle(),
        focusNewWindows: Bool = true,
        minColumnWidth: Double = 200
    ) {
        self.gap = gap
        self.presetWidths = presetWidths
        self.defaultWidth = defaultWidth
        self.centerMode = centerMode
        self.centerSingleWindow = centerSingleWindow
        self.parking = parking
        self.focusNewWindows = focusNewWindows
        self.minColumnWidth = minColumnWidth
    }
}
