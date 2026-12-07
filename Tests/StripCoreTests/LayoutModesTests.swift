import Testing
@testable import StripCore

/// 「居中 / 平铺」两种全局模式的行为。
struct LayoutModesTests {
    let main = Display(id: "main", frame: Rect(x: 0, y: 0, width: 1600, height: 1000))
    let side = Display(id: "side", frame: Rect(x: 1600, y: 0, width: 1200, height: 800))

    func centeredWidth(_ display: Display) -> Double {
        display.viewport.width * StripConfig.centeredWidthRatio
    }

    // MARK: - 居中模式

    @Test func centeredModeStacksEveryWindowInTheMiddle() throws {
        var d = DisplayStrips(displays: [main], mode: .centered)
        d.setPolicy(mode: .centered, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)

        #expect(d.strips["main"]?.isEmpty == true, "居中模式不进平铺条带")
        let placements = d.layout()
        #expect(placements.count == 2)
        let frames = placements.map(\.frame)
        #expect(frames[0] == frames[1], "第二个直接盖在第一个上面")
        #expect(frames[0].width == centeredWidth(main))
        #expect(frames[0].height == main.viewport.height, "高度铺满可用区")
        #expect(abs(frames[0].midX - main.viewport.midX) < 0.001)
        #expect(frames[0].y == main.viewport.y)
    }

    @Test func centeredModeKeepsWorkingAfterAWindowCloses() throws {
        var d = DisplayStrips(displays: [main], mode: .centered)
        d.setPolicy(mode: .centered, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.remove(WindowID(2))
        let placements = d.layout()
        #expect(placements.count == 1)
        #expect(placements[0].window == WindowID(1))
        #expect(placements[0].frame.width == centeredWidth(main))
    }

    @Test func centeredModeFocusStepsCycleStackedWindows() {
        var d = DisplayStrips(displays: [main], mode: .centered)
        d.setPolicy(mode: .centered, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.insert(WindowID(3), on: "main", focus: true)
        #expect(d.focusedCentered == WindowID(3))
        let leftFromLast = d.focusLeft()
        #expect(leftFromLast)
        #expect(d.focusedCentered == WindowID(2))
        let leftFromMiddle = d.focusLeft()
        #expect(leftFromMiddle)
        #expect(d.focusedCentered == WindowID(1))
        let leftFromFirst = d.focusLeft()
        #expect(!leftFromFirst)
        #expect(d.focusedCentered == WindowID(1))
        let last = d.focusLast()
        #expect(last)
        #expect(d.focusedCentered == WindowID(3))
        let first = d.focusFirst()
        #expect(first)
        #expect(d.focusedCentered == WindowID(1))
    }

    @Test func eachScreenCentersItsOwnWindows() throws {
        var d = DisplayStrips(displays: [main, side], mode: .centered)
        d.setPolicy(mode: .centered, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "side", focus: true)
        let one = try #require(d.layout().first { $0.window == WindowID(1) })
        let two = try #require(d.layout().first { $0.window == WindowID(2) })
        #expect(abs(one.frame.midX - main.viewport.midX) < 0.001)
        #expect(abs(two.frame.midX - side.viewport.midX) < 0.001)
        #expect(one.frame.width == centeredWidth(main))
        #expect(two.frame.width == centeredWidth(side))
    }

    // MARK: - 平铺模式

    @Test func tilingModeCentersOneWindowAndTilesTwo() throws {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)

        let single = try #require(d.layout().first)
        #expect(single.frame.width == centeredWidth(main), "只剩一个窗口时居中，宽度 3/4")
        #expect(abs(single.frame.midX - main.viewport.midX) < 0.001)

        d.insert(WindowID(2), on: "main", focus: true)
        let strip = try #require(d.strips["main"])
        let both = d.layout()
        #expect(both.count == 2)
        #expect(both[0].frame.x != both[1].frame.x, "两个窗口并排，不叠在一起")
        #expect(both[0].frame.width == strip.width(at: 0), "回到平铺列宽")
        #expect(both[0].frame.x == main.viewport.x + d.config.gap, "默认列宽 1/2 屏，第一列贴着左边缘")

        // 平铺的规矩：两个窗口都完整可见、互不重叠、宽度不被压缩。
        #expect(both.allSatisfy { $0.visibility == .visible })
        #expect(both[0].frame.maxX <= both[1].frame.minX, "两个窗口不重叠")
        #expect(both.allSatisfy { $0.frame.minX >= main.viewport.minX && $0.frame.maxX <= main.viewport.maxX })
        #expect(both[1].frame.width == strip.width(at: 1), "列宽不因为窗口变多而压缩")
        #expect(both[1].isFocused && !both[0].isFocused)
    }

    /// 三个窗口时两列放不下：视口跟着焦点滚，焦点窗口完整可见，最前面的窗口停靠在左边缘。
    @Test func tilingModeScrollsTheViewportToTheFocusedWindow() throws {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.insert(WindowID(3), on: "main", focus: true)

        let strip = try #require(d.strips["main"])
        let p = d.layout()
        #expect(p.count == 3)
        #expect(p.allSatisfy { $0.frame.width == strip.width(at: 0) }, "列宽不压缩")
        #expect(strip.viewOffset > 0, "放不下时视口跟着焦点滚")
        #expect(p.map(\.visibility) == [.parkedLeft, .visible, .visible])
        let focused = try #require(p.first { $0.isFocused })
        #expect(focused.frame.minX >= main.viewport.minX && focused.frame.maxX <= main.viewport.maxX,
                "焦点窗口完整可见")
        #expect(p[0].frame.minX < p[1].frame.minX && p[1].frame.minX < p[2].frame.minX, "顺序不变")
    }

    @Test func closingBackToOneWindowReturnsToCenter() throws {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.remove(WindowID(2))
        let p = try #require(d.layout().first)
        #expect(p.frame.width == centeredWidth(main))
        #expect(abs(p.frame.midX - main.viewport.midX) < 0.001)
    }

    // MARK: - 模式切换

    @Test func switchingModeRearrangesExistingWindows() throws {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.insert(WindowID(3), on: "main", focus: true)
        #expect(d.strips["main"]?.columns.map(\.window) == [WindowID(1), WindowID(2), WindowID(3)])

        // 切到居中：全部浮到屏幕正中，条带清空。
        d.setPolicy(mode: .centered, rules: [:], bundles: [:])
        #expect(d.strips["main"]?.isEmpty == true)
        #expect(d.centered.count == 3)
        let frames = d.layout().map(\.frame)
        #expect(frames.allSatisfy { $0 == frames[0] }, "三个窗口完全重叠")

        // 切回平铺：顺序和数量都不变。
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        #expect(d.strips["main"]?.columns.map(\.window) == [WindowID(1), WindowID(2), WindowID(3)])
        #expect(d.centered.isEmpty)
    }

    @Test func modeSwitchKeepsTheFocusedWindow() throws {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.focus(WindowID(1))
        d.setPolicy(mode: .centered, rules: [:], bundles: [:])
        #expect(d.focusedCentered == WindowID(1))
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        #expect(d.focusedCentered == nil)
        #expect(d.activeStrip?.focusedWindow == WindowID(1))
    }

    // MARK: - 总是居中的 App

    @Test func markedAppWindowsNeverEnterTheStrip() throws {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: ["app.safari": .centered], bundles: [WindowID(1): "app.safari"])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)

        #expect(d.isCentered(WindowID(1)))
        #expect(d.strips["main"]?.columns.map(\.window) == [WindowID(2)], "被标记的 App 不进条带")
        let overlay = try #require(d.layout().first { $0.window == WindowID(1) })
        #expect(overlay.frame.width == centeredWidth(main))
        #expect(abs(overlay.frame.midX - main.viewport.midX) < 0.001)
    }

    @Test func markingAnAppKeepsItsPlaceInTheStrip() throws {
        let bundles = [WindowID(1): "app.safari", WindowID(2): "app.notes"]
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: [:], bundles: bundles)
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        #expect(d.strips["main"]?.columns.map(\.window) == [WindowID(1), WindowID(2)])

        // 标记 Safari：它的窗口浮到中间，其它窗口照旧平铺。
        d.setPolicy(mode: .tiling, rules: ["app.safari": .centered], bundles: bundles)
        #expect(d.isCentered(WindowID(1)))
        #expect(d.strips["main"]?.columns.map(\.window) == [WindowID(2)])

        // 取消标记：放回原来的位置。
        d.setPolicy(mode: .tiling, rules: [:], bundles: bundles)
        #expect(!d.isCentered(WindowID(1)))
        #expect(d.strips["main"]?.columns.map(\.window) == [WindowID(1), WindowID(2)])
    }

    @Test func markingAnAppCentersAllOfItsWindows() throws {
        let bundles = [WindowID(1): "app.safari", WindowID(2): "app.safari", WindowID(3): "app.notes"]
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: ["app.safari": .centered], bundles: bundles)
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.insert(WindowID(3), on: "main", focus: true)
        #expect(d.isCentered(WindowID(1)) && d.isCentered(WindowID(2)))
        #expect(!d.isCentered(WindowID(3)))
        #expect(d.strips["main"]?.columns.map(\.window) == [WindowID(3)])
    }

    @Test func alwaysCenteredListIsIndependentOfTheGlobalMode() throws {
        var d = DisplayStrips(displays: [main], mode: .centered)
        d.setPolicy(mode: .centered, rules: ["app.safari": .centered], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        #expect(d.isCentered(WindowID(1)))
        #expect(d.alwaysCenteredApps == Set(["app.safari"]))
        #expect(d.layoutMode == .centered)
    }

    /// 窗口归属晚于开窗才知道时，知道 App 后立刻按名单重新摆放。
    @Test func learningTheBundleLaterStillAppliesTheRule() throws {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: ["app.safari": .centered], bundles: [:])
        d.insert(WindowID(1), on: "main", focus: true)
        #expect(!d.isCentered(WindowID(1)), "还不知道窗口属于哪个 App，先留在条带")
        d.updateBundles([WindowID(1): "app.safari"])
        #expect(d.isCentered(WindowID(1)), "知道归属后按名单浮到中间")
        #expect(d.strips["main"]?.isEmpty == true)
    }

    // MARK: - 焦点

    @Test func stripFocusStepsGiveUpTheCenteredFocus() throws {
        let bundles = [WindowID(1): "app.safari", WindowID(2): "app.notes", WindowID(3): "app.notes"]
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: ["app.safari": .centered], bundles: bundles)
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.insert(WindowID(3), on: "main", focus: true)
        d.focus(WindowID(1))
        #expect(d.focusedCentered == WindowID(1))
        let moved = d.focusLeft()
        #expect(moved)
        #expect(d.focusedCentered == nil, "焦点回到条带后浮层不再占焦点")
        #expect(d.activeStrip?.focusedWindow == WindowID(2))
    }

    @Test func focusedCenteredWindowIsReportedAsFocused() throws {
        var d = DisplayStrips(displays: [main], mode: .tiling)
        d.setPolicy(mode: .tiling, rules: ["app.safari": .centered], bundles: [WindowID(1): "app.safari"])
        d.insert(WindowID(1), on: "main", focus: true)
        d.insert(WindowID(2), on: "main", focus: true)
        d.focus(WindowID(1))
        let overlay = try #require(d.layout().first { $0.window == WindowID(1) })
        #expect(overlay.isFocused)
        #expect(d.layout().first { $0.window == WindowID(2) }?.isFocused == false)
    }
}
