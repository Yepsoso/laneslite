import Testing
@testable import StripCore

/// 混合模式：双窗层占左右，其余窗口全部居中浮在最上层。
struct MixedModeTests {
    let main = Display(id: "main", frame: Rect(x: 0, y: 0, width: 1600, height: 1000))

    @Test func everyWindowExceptThePairIsCentered() throws {
        var d = DisplayStrips(displays: [main], mode: .mixed)
        d.setPolicy(mode: .mixed, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)

        #expect(d.strips["main"]?.isEmpty == true, "混合模式不进平铺条带")
        #expect(d.isCentered(WindowID(1)) && d.isCentered(WindowID(2)))
        let placements = d.layout()
        #expect(placements.count == 2)
        for placement in placements {
            #expect(abs(placement.frame.midX - main.viewport.midX) < 0.001)
        }
    }

    /// 没有指定规则的 App 也是居中：混合模式下「没指定」就是全部居中。
    @Test func appsWithoutARuleAlsoStayCentered() throws {
        var d = DisplayStrips(displays: [main], mode: .mixed)
        d.setPolicy(mode: .mixed, rules: [:],
                    bundles: [WindowID(1): "app.safari", WindowID(2): "app.notes"])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        #expect(d.isCentered(WindowID(1)))
        #expect(d.isCentered(WindowID(2)))
    }

    /// 双窗层的窗口不参与条带，也不参与居中浮层：它由双窗层自己摆位置。
    @Test func pairWindowsAreNeitherTiledNorCentered() throws {
        var d = DisplayStrips(displays: [main], mode: .mixed)
        d.setPolicy(mode: .mixed, rules: [:],
                    bundles: [WindowID(1): "app.safari", WindowID(2): "app.notes"])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.setPairWindows([WindowID(1)])

        #expect(d.isPairWindow(WindowID(1)))
        #expect(!d.isCentered(WindowID(1)), "双窗层的窗口不进居中浮层")
        #expect(d.isCentered(WindowID(2)))
        let placed = d.layout().map(\.window)
        #expect(!placed.contains(WindowID(1)), "双窗层的窗口不由条带和浮层摆放")
        #expect(placed.contains(WindowID(2)))
    }

    /// 双窗层的窗口留在条带里只是记着它属于哪块屏，不会出现在条带的布局结果上。
    @Test func pairWindowsAreNotWrittenByTheStrip() throws {
        var d = DisplayStrips(displays: [main], mode: .mixed)
        d.setPolicy(mode: .mixed, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.setPairWindows([WindowID(1)])
        #expect(d.centered.map(\.column.window) == [WindowID(2)], "双窗层的窗口不进居中浮层")
        let placed = d.layout().map(\.window)
        #expect(!placed.contains(WindowID(1)), "条带不会给双窗层的窗口写位置")
        #expect(d.displayID(for: WindowID(1)) == "main", "但还记得它属于哪块屏")
    }

    /// 混合模式下居中浮层是常驻的一层：所有窗口都要写位置，不等焦点。
    @Test func theCenteredLayerIsAlwaysWrittenInMixedMode() {
        var d = DisplayStrips(displays: [main], mode: .mixed)
        d.setPolicy(mode: .mixed, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.focus(WindowID(1))
        #expect(d.centersAllWindows)
        #expect(d.shouldApplyLayout(to: WindowID(2), systemFocusedWindow: WindowID(1)),
                "不是焦点也要摆位置，否则浮层会掉出屏幕")
    }

    /// 没设过宽度的 App 在混合模式下用窄档：中间那条缝留给居中浮层。
    @Test func unconfiguredAppsUseTheNarrowBandInMixedMode() {
        var d = DisplayStrips(displays: [main], mode: .mixed)
        d.setPolicy(mode: .mixed, rules: [:], bundles: [WindowID(1): "app.safari"])
        #expect(d.centeredWidth(for: WindowID(1)) == .narrow)
    }

    /// 自己设过宽度的 App 照自己的档位来。
    @Test func configuredAppsKeepTheirOwnBand() {
        var d = DisplayStrips(displays: [main], mode: .mixed)
        d.setPolicy(mode: .mixed, rules: [:],
                    bundles: [WindowID(1): "app.safari"],
                    widths: ["app.safari": .wide])
        #expect(d.centeredWidth(for: WindowID(1)) == .wide)
    }

    /// 居中模式下没设过宽度的 App 用默认档（中）。
    @Test func unconfiguredAppsUseTheDefaultBandOutsideMixedMode() {
        var d = DisplayStrips(displays: [main], mode: .centered)
        d.setPolicy(mode: .centered, rules: [:], bundles: [WindowID(1): "app.safari"])
        #expect(d.centeredWidth(for: WindowID(1)) == .defaultWidth)
    }

    /// 混合模式里没指定规则的窗口照样居中，不会退回条带。
    @Test func mixedModeNeverFallsBackToTheStrip() throws {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        #expect(d.strips["main"]?.columns.count == 2)

        d.setPolicy(mode: .mixed, rules: [:], bundles: [:])
        #expect(d.strips["main"]?.isEmpty == true)
        #expect(d.centered.count == 2)
    }
}
