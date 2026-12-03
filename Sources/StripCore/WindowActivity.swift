import Foundation

/// 窗口为什么暂时不参与布局。
public enum SuspensionReason: String, Equatable, Sendable, CaseIterable {
    /// 窗口自己最小化了（AX kAXWindowMiniaturizedNotification）。
    case minimized
    /// 整个 App 被隐藏了（⌘H，NSWorkspace.didHideApplicationNotification）。
    case hidden
}

/// 窗口的「活动状态」。
///
/// 最小化或隐藏的窗口不能留在布局里：给它们写位置会把它们叫回屏幕，
/// 给它们 raise 会直接取消最小化、让隐藏的 App 重新出现。
/// 所以先停用，布局时跳过；恢复后再放回条带。
public enum WindowActivity: Equatable, Sendable {
    /// 正常参与布局。
    case active
    /// 停用：布局跳过，不写位置、不 raise、不激活。
    case suspended(SuspensionReason)

    public var isSuspended: Bool {
        if case .suspended = self { return true }
        return false
    }

    /// 停用的原因；没有停用时是 nil。
    public var reason: SuspensionReason? {
        if case .suspended(let reason) = self { return reason }
        return nil
    }

    /// 平台层每次布局前的兜底判断：窗口自己报的状态 + 它的 App 是否被隐藏。
    ///
    /// 两个信号同时成立时记「最小化」——停用的原因定下来就不再变
    /// （`DisplayStrips.suspend` 是幂等的），恢复时靠两个信号重新判定，
    /// 不至于卡在停用状态。
    public static func resolve(isMinimized: Bool, appIsHidden: Bool) -> WindowActivity {
        if isMinimized { return .suspended(.minimized) }
        if appIsHidden { return .suspended(.hidden) }
        return .active
    }

    /// 兜底恢复的宽限期（秒）。
    ///
    /// AX 和工作区的状态比通知晚一点落定：刚最小化 / 刚隐藏的一小段时间里，
    /// 读到的还是旧值（「没有最小化」）。这时候信它、把它放回条带并写位置，
    /// 正好把刚最小化的窗口叫回屏幕——所以要等状态稳了再恢复。
    public static let resumeGracePeriod: TimeInterval = 0.35

    /// 兜底逻辑现在能不能把这个窗口恢复回来。
    ///
    /// - Parameters:
    ///   - suspendedAt: 停用的时刻；没有停用记录（nil）说明它本来就该是活的。
    ///   - now: 当前时刻。
    ///   - grace: 宽限期，默认 `resumeGracePeriod`。
    public static func canResume(suspendedAt: Date?, now: Date,
                                  grace: TimeInterval = resumeGracePeriod) -> Bool {
        guard let suspendedAt else { return true }
        return now.timeIntervalSince(suspendedAt) >= grace
    }
}
