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
        #expect(WindowModes(defaults: makeDefaults()).rules.isEmpty)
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

    @Test func rulesSurviveRestart() {
        let defaults = makeDefaults()
        var modes = WindowModes(defaults: defaults)
        modes.setRule(.pairLeft, for: "com.apple.Safari")
        modes.setRule(.pairRight, for: "com.apple.Terminal")
        modes.save(to: defaults)
        let reloaded = WindowModes(defaults: defaults)
        #expect(reloaded.rule(for: "com.apple.Safari") == .pairLeft)
        #expect(reloaded.rule(for: "com.apple.Terminal") == .pairRight)
        #expect(reloaded.rule(for: "com.apple.Safari2") == nil)
    }

    @Test func unknownRuleIsDropped() {
        let defaults = makeDefaults()
        defaults.set(["app.a": "mosaic", "app.b": "centered"], forKey: WindowModes.rulesKey)
        let modes = WindowModes(defaults: defaults)
        #expect(modes.rule(for: "app.a") == nil, "认不出来的规则丢掉")
        #expect(modes.rule(for: "app.b") == .centered)
    }

    @Test func togglingTheSameRuleTwiceRemovesIt() {
        var modes = WindowModes()
        modes.toggleRule(.pairLeft, for: "app.one")
        modes.toggleRule(.pairLeft, for: "app.one")
        #expect(modes.rules.isEmpty)
        modes.toggleRule(.centered, for: "")
        #expect(modes.rules.isEmpty, "空 bundleID 不进规则表")
    }

    @Test func removingOneAppKeepsTheOthers() {
        var modes = WindowModes(rules: ["app.a": .pairLeft, "app.b": .pairRight])
        modes.removeRule(for: "app.a")
        #expect(modes.rule(for: "app.a") == nil)
        #expect(modes.rule(for: "app.b") == .pairRight)
        modes.removeRule(for: "app.missing")
        #expect(modes.rule(for: "app.b") == .pairRight)
    }

    @Test func markedAppsAreSortedForStableOutput() {
        var modes = WindowModes(rules: ["z.app": .centered, "a.app": .pairLeft, "m.app": .pairRight])
        #expect(modes.markedApps == ["a.app", "m.app", "z.app"])
    }

    @Test func pairRulesKnowTheirSide() {
        #expect(WindowRule.pairLeft.pairSlot == 0)
        #expect(WindowRule.pairRight.pairSlot == 1)
        #expect(WindowRule.tiling.pairSlot == nil)
        #expect(WindowRule.centered.pairSlot == nil)
    }

    // MARK: - 双窗宽度

    @Test func eachSideKeepsItsOwnWidth() {
        var modes = WindowModes()
        modes.setPairWidth(.narrow, for: 0)
        modes.setPairWidth(.wide, for: 1)
        #expect(modes.pairWidth(for: 0) == .narrow)
        #expect(modes.pairWidth(for: 1) == .wide)
    }

    @Test func pairWidthsSurviveRestart() {
        let defaults = makeDefaults()
        var modes = WindowModes(defaults: defaults)
        modes.setPairWidth(.narrow, for: 0)
        modes.setPairWidth(.medium, for: 1)
        modes.save(to: defaults)
        let reloaded = WindowModes(defaults: defaults)
        #expect(reloaded.pairWidth(for: 0) == .narrow)
        #expect(reloaded.pairWidth(for: 1) == .medium)
    }

    @Test func pairWidthCyclesThroughThreeSizes() {
        var modes = WindowModes()
        #expect(modes.cyclePairWidth(for: 0) == .wide, "默认「中」→ 宽")
        #expect(modes.cyclePairWidth(for: 0) == .narrow)
        #expect(modes.cyclePairWidth(for: 0) == .medium)
    }

    /// 切到混合模式：两侧还没设过宽度就先按窄起步，中间留给居中浮层。
    @Test func mixedModeStartsWithNarrowPairSides() {
        var modes = WindowModes()
        modes.setMode(.mixed)
        #expect(modes.pairWidth(for: 0) == .narrow)
        #expect(modes.pairWidth(for: 1) == .narrow)
    }

    /// 用户自己调过的宽度，切模式时不覆盖。
    @Test func switchingModeKeepsTheWidthTheUserSet() {
        var modes = WindowModes()
        modes.setPairWidth(.wide, for: 0)
        modes.setMode(.mixed)
        #expect(modes.pairWidth(for: 0) == .wide)
    }

    // MARK: - 居中宽度

    @Test func centeredWidthsAreKeptPerApp() {
        var modes = WindowModes()
        modes.setWidth(.narrow, for: "app.a")
        #expect(modes.width(for: "app.a") == .narrow)
        #expect(modes.width(for: "app.b") == .defaultWidth, "没设置过的 App 用默认档")
    }

    @Test func centeredWidthCyclesThroughThreeSizes() {
        var modes = WindowModes()
        #expect(modes.cycleWidth(for: "app.a") == .wide, "默认「中」→ 宽")
        #expect(modes.cycleWidth(for: "app.a") == .narrow)
        #expect(modes.cycleWidth(for: "app.a") == .medium)
    }

    // MARK: - 老配置迁移

    /// 老版本存的是「总是居中的 App」名单，读回来时要变成居中规则。
    @Test func legacyCenteredListBecomesCenteredRules() {
        let defaults = makeDefaults()
        defaults.set(["com.apple.Safari", "com.apple.Terminal"], forKey: "alwaysCenteredBundleIDs")
        let modes = WindowModes(defaults: defaults)
        #expect(modes.rule(for: "com.apple.Safari") == .centered)
        #expect(modes.rule(for: "com.apple.Terminal") == .centered)
        #expect(modes.markedApps == ["com.apple.Safari", "com.apple.Terminal"])
    }

    /// 新规则表存在时，老名单不再起作用。
    @Test func newRulesWinOverTheLegacyList() {
        let defaults = makeDefaults()
        defaults.set(["com.apple.Safari"], forKey: "alwaysCenteredBundleIDs")
        defaults.set(["com.apple.Safari": "pairLeft"], forKey: WindowModes.rulesKey)
        let modes = WindowModes(defaults: defaults)
        #expect(modes.rule(for: "com.apple.Safari") == .pairLeft)
    }
}
