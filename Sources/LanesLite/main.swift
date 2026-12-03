#if os(macOS)
import AppKit

// 菜单栏 App：不出现在 Dock（Info.plist 里也设了 LSUIElement=YES）。
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
#else
// Linux / 其他平台：只有 StripCore 可用，App 本体需要 macOS。
print("LanesLite 需要 macOS 13+ 运行。在 Linux 上请运行 `swift test` 验证 StripCore。")
#endif
