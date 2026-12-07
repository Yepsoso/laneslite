import Foundation
import Testing
@testable import StripCore

/// 居中宽度的三档（窄 / 中 / 宽）+ 每个 App 各记各的一档。
struct CenteredWidthTests {
    let main = Display(id: "main", frame: Rect(x: 0, y: 0, width: 1600, height: 1000))

    func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "dev.yup.laneslite.tests.\(UUID().uuidString)")!
    }

    // MARK: - 档位本身

    @Test func ratiosAreNarrowMediumWide() {
        #expect(CenteredWidth.narrow.ratio == 0.5)
        #expect(CenteredWidth.medium.ratio == 0.75)
        #expect(CenteredWidth.wide.ratio == 0.9)
        #expect(CenteredWidth.defaultWidth == .medium, "默认是「中」")
        #expect(CenteredWidth.allCases == [.narrow, .medium, .wide])
    }

    @Test func cycleGoesNarrowToMediumToWide() {
        #expect(CenteredWidth.narrow.next == .medium)
        #expect(CenteredWidth.medium.next == .wide)
        #expect(CenteredWidth.wide.next == .narrow, "宽再按一次回到窄")
    }

    // MARK: - 每个 App 各记各的

    @Test func eachAppKeepsItsOwnWidth() {
        var modes = WindowModes()
        modes.setWidth(.wide, for: "app.a")
        modes.setWidth(.narrow, for: "app.b")
        #expect(modes.width(for: "app.a") == .wide)
        #expect(modes.width(for: "app.b") == .narrow)
        #expect(modes.width(for: "app.never") == .medium, "没设过的 App 用默认档")
        #expect(modes.width(for: "") == .medium, "空 bundleID 用默认档")
    }

    @Test func widthsSurviveRestart() {
        let defaults = makeDefaults()
        var modes = WindowModes(defaults: defaults)
        modes.setWidth(.narrow, for: "app.a")
        modes.save(to: defaults)
        let reloaded = WindowModes(defaults: defaults)
        #expect(reloaded.width(for: "app.a") == .narrow)
        #expect(reloaded.width(for: "app.b") == .medium)
    }

    @Test func unknownStoredWidthFallsBackToDefault() {
        let defaults = makeDefaults()
        defaults.set(["app.a": "gigantic", "app.b": "wide"], forKey: WindowModes.widthsKey)
        let modes = WindowModes(defaults: defaults)
        #expect(modes.width(for: "app.a") == .medium, "认不出来的档位回落默认")
        #expect(modes.width(for: "app.b") == .wide)
    }

    @Test func cyclingStoresTheNewWidth() {
        var modes = WindowModes()
        #expect(modes.cycleWidth(for: "app.a") == .wide, "默认「中」→ 宽")
        #expect(modes.width(for: "app.a") == .wide)
        #expect(modes.cycleWidth(for: "app.a") == .narrow)
        #expect(modes.cycleWidth(for: "app.a") == .medium)
        #expect(modes.width(for: "app.a") == .medium)
        #expect(modes.width(for: "app.b") == .medium, "别的 App 不受影响")
    }

    // MARK: - 布局按 App 的档位

    @Test func centeredModeUsesEachAppsOwnWidth() throws {
        var d = DisplayStrips(displays: [main], mode: .centered)
        d.setPolicy(mode: .centered, rules: [:],
                    bundles: [WindowID(1): "app.a", WindowID(2): "app.b"],
                    widths: ["app.a": .narrow, "app.b": .wide])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)

        let one = try #require(d.layout().first { $0.window == WindowID(1) })
        let two = try #require(d.layout().first { $0.window == WindowID(2) })
        #expect(abs(one.frame.width - main.viewport.width * CenteredWidth.narrow.ratio) < 0.001)
        #expect(abs(two.frame.width - main.viewport.width * CenteredWidth.wide.ratio) < 0.001)
        #expect(one.frame.height == main.viewport.height, "高度一样铺满可用区")
        #expect(two.frame.height == main.viewport.height)
        #expect(abs(one.frame.midX - main.viewport.midX) < 0.001, "两种宽度都居中")
        #expect(abs(two.frame.midX - main.viewport.midX) < 0.001)
    }

    @Test func tilingModeSingleWindowUsesItsAppsWidth() throws {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [WindowID(1): "app.a"], widths: ["app.a": .wide])
        d.insert(WindowID(1), on: "main", focus: true)

        let p = try #require(d.layout().first)
        #expect(abs(p.frame.width - main.viewport.width * CenteredWidth.wide.ratio) < 0.001)
        #expect(abs(p.frame.midX - main.viewport.midX) < 0.001)
    }

    @Test func alwaysCenteredAppUsesItsOwnWidth() throws {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: ["app.a": .centered], bundles: [WindowID(1): "app.a"], widths: ["app.a": .narrow])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)

        let overlay = try #require(d.layout().first { $0.window == WindowID(1) })
        #expect(abs(overlay.frame.width - main.viewport.width * CenteredWidth.narrow.ratio) < 0.001)
        #expect(abs(overlay.frame.midX - main.viewport.midX) < 0.001)
    }

    @Test func changingTheWidthRearrangesRightAway() throws {
        var d = DisplayStrips(displays: [main], mode: .centered)
        d.setPolicy(mode: .centered, rules: [:], bundles: [WindowID(1): "app.a"], widths: ["app.a": .medium])
        d.insert(WindowID(1), on: "main", focus: true)
        #expect(abs(try #require(d.layout().first).frame.width - main.viewport.width * CenteredWidth.medium.ratio) < 0.001)

        // 换成「宽」，不用重开关窗就要立刻按新宽度摆。
        d.setPolicy(mode: .centered, rules: [:], bundles: [WindowID(1): "app.a"], widths: ["app.a": .wide])
        #expect(abs(try #require(d.layout().first).frame.width - main.viewport.width * CenteredWidth.wide.ratio) < 0.001)
    }

    @Test func windowWithoutKnownAppUsesDefaultWidth() throws {
        var d = DisplayStrips(displays: [main], mode: .centered)
        d.setPolicy(mode: .centered, rules: [:], bundles: [:], widths: ["app.a": .wide])
        d.insert(WindowID(1), on: "main", focus: true)
        let p = try #require(d.layout().first)
        #expect(abs(p.frame.width - main.viewport.width * CenteredWidth.defaultWidth.ratio) < 0.001,
                "还不知道属于哪个 App 时用默认档")
    }

    @Test func stripSingleWindowUsesGivenWidth() throws {
        var s = Strip(viewport: Rect(x: 0, y: 0, width: 1000, height: 800))
        s.append(WindowID(1))
        let narrow = try #require(s.layout(centeredWidth: .narrow).first)
        #expect(narrow.frame.width == 500)
        #expect(abs(narrow.frame.midX - 500) < 0.001)
        let wide = try #require(s.layout(centeredWidth: .wide).first)
        #expect(abs(wide.frame.width - 900) < 0.001)
        #expect(abs(wide.frame.midX - 500) < 0.001)
    }
}
