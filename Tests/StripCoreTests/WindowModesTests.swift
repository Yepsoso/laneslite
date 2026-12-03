import Foundation
import Testing
@testable import StripCore

struct WindowModesTests {
    /// 每个测试用独立的 UserDefaults 域，互不干扰。
    func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "dev.yup.laneslite.tests.\(UUID().uuidString)")!
    }

    @Test func defaultIsCentered() {
        #expect(WindowModes().mode == .centered)
        #expect(WindowModes(defaults: makeDefaults()).mode == .centered)
        #expect(WindowModes(defaults: makeDefaults()).apps.isEmpty)
    }

    @Test func modeSurvivesRestart() {
        let defaults = makeDefaults()
        var modes = WindowModes(defaults: defaults)
        modes.mode = .tiling
        modes.save(to: defaults)
        // 重新读一次，等价于重启 App。
        #expect(WindowModes(defaults: defaults).mode == .tiling)
    }

    @Test func unknownModeFallsBackToCentered() {
        let defaults = makeDefaults()
        defaults.set("mosaic", forKey: WindowModes.modeKey)
        #expect(WindowModes(defaults: defaults).mode == .centered)
    }

    @Test func alwaysCenteredListIsStoredByBundleID() {
        let defaults = makeDefaults()
        var modes = WindowModes(defaults: defaults)
        modes.toggle(app: "com.apple.Safari")
        modes.toggle(app: "com.apple.Terminal")
        modes.save(to: defaults)
        let reloaded = WindowModes(defaults: defaults)
        #expect(reloaded.apps == ["com.apple.Safari", "com.apple.Terminal"])
        #expect(reloaded.isAlwaysCentered("com.apple.Safari"))
        #expect(!reloaded.isAlwaysCentered("com.apple.Safari2"))
    }

    @Test func togglingTwiceRemovesTheApp() {
        var modes = WindowModes()
        modes.toggle(app: "app.one")
        modes.toggle(app: "app.one")
        #expect(modes.apps.isEmpty)
        modes.toggle(app: "")
        #expect(modes.apps.isEmpty, "空 bundleID 不进名单")
    }

    @Test func removingOneAppKeepsTheOthers() {
        var modes = WindowModes(apps: ["app.a", "app.b"])
        modes.remove(app: "app.a")
        #expect(modes.apps == ["app.b"])
        modes.remove(app: "app.missing")
        #expect(modes.apps == ["app.b"])
    }

    @Test func savedListIsSortedForStableOutput() {
        let defaults = makeDefaults()
        var modes = WindowModes(apps: ["z.app", "a.app", "m.app"])
        modes.save(to: defaults)
        #expect(defaults.stringArray(forKey: WindowModes.appsKey) == ["a.app", "m.app", "z.app"])
    }
}
