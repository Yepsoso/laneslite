#if os(macOS)
import AppKit

/// 启动时的“环境体检”：台前调度、其他窗口管理器。只提示，不改用户设置。
enum ConflictChecker {
    /// 已知会和我们抢窗口的 App（bundle id 以各自安装包为准，未逐一在真机上核实）。
    static let knownManagers: [String: String] = [
        "com.knollsoft.Rectangle": "Rectangle",
        "com.crowdcafe.windowmagnet": "Magnet",
        "com.amethyst.Amethyst": "Amethyst",
        "bobko.aerospace": "AeroSpace",
        "org.hammerspoon.Hammerspoon": "Hammerspoon（若装了 PaperWM.spoon 等）",
    ]

    static func currentWarnings() -> [String] {
        var out: [String] = []
        if isStageManagerOn {
            out.append("台前调度已开启：它会自己分组/藏窗口，和条带冲突。请在控制中心关闭。")
        }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        for (bid, name) in knownManagers where running.contains(bid) {
            out.append("\(name) 正在运行：两个窗口管理器会互相抢窗口，建议先退出。")
        }
        // yabai 是命令行守护进程，没有 bundle id，按进程名找。
        if NSWorkspace.shared.runningApplications.contains(where: { $0.localizedName == "yabai" }) {
            out.append("yabai 正在运行：建议先停止（yabai --stop-service）。")
        }
        return out
    }

    /// 台前调度开关：社区普遍用 `defaults read com.apple.WindowManager GloballyEnabled`，
    /// Apple 没有公开文档，属于“读私有偏好”，只读不写、读不到就当关。
    static var isStageManagerOn: Bool {
        let v = CFPreferencesCopyAppValue("GloballyEnabled" as CFString, "com.apple.WindowManager" as CFString)
        return (v as? Bool) ?? false
    }
}
#endif
