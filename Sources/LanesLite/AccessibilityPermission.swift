#if os(macOS)
import AppKit
import ApplicationServices

/// Accessibility（辅助功能）权限：移动/缩放别的 App 窗口唯一的公开途径。
final class AccessibilityPermission {
    private var pollTimer: Timer?

    var isTrusted: Bool { AXIsProcessTrusted() }

    /// 弹系统授权框 + 打开“隐私与安全性 › 辅助功能”，然后每秒轮询，授权后回调。
    func requestAndWait(onGranted: @escaping () -> Void) {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        openSettings()

        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] t in
            guard AXIsProcessTrusted() else { return }
            t.invalidate()
            self?.pollTimer = nil
            onGranted()
        }
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
#endif
