import Testing
@testable import StripCore

struct SingleWindowLayoutTests {
    let viewport = Rect(x: -1400, y: 30, width: 1200, height: 800)

    @Test func defaultWidthAndEqualMargins() throws {
        var s = Strip(viewport: viewport)
        s.append(WindowID(1))
        let p = try #require(s.layout().first)
        #expect(s.config.centerSingleWindow)
        #expect(s.columns[0].width == .proportion(0.5))
        // 居中的宽度统一是可用屏宽的 3/4，和列宽记录无关。
        #expect(p.frame.width == viewport.width * StripConfig.centeredWidthRatio)
        #expect(abs((p.frame.minX - viewport.minX) - (viewport.maxX - p.frame.maxX)) < 0.001)
        #expect(p.frame.y == viewport.y && p.frame.height == viewport.height)
        #expect(p.visibility == .visible && p.isFocused)
        #expect(s.layout(offset: 900) == s.layout())
    }

    @Test func cycleWidthAndResizeKeepCenterAndColumnWidth() throws {
        var s = Strip(viewport: viewport)
        s.append(WindowID(1), width: .fixed(450))
        for _ in 0..<4 {
            let p = try #require(s.layout().first)
            #expect(p.frame.width == viewport.width * StripConfig.centeredWidthRatio)
            #expect(abs(p.frame.midX - s.viewport.midX) < 0.001)
            s.cycleFocusedWidth()
        }
        s.setViewport(Rect(x: 100, y: -800, width: 900, height: 700))
        #expect(abs(try #require(s.layout().first).frame.midX - s.viewport.midX) < 0.001)
    }

    /// 居中宽度是配置常量，不随列宽变化；列宽记录照旧保留。
    @Test(arguments: [ColumnWidth.fixed(1200), .fixed(1800), .proportion(1), .proportion(1.5)])
    func centeredWidthIsAlwaysThreeQuarters(width: ColumnWidth) throws {
        var s = Strip(viewport: viewport)
        s.append(WindowID(1), width: width)
        let p = try #require(s.layout().first)
        #expect(p.frame.width == viewport.width * StripConfig.centeredWidthRatio)
        #expect(abs(p.frame.midX - viewport.midX) < 0.001)
        #expect(s.columns[0].width == width, "列宽记录不被覆盖")
    }

    @Test func windowCountTransitionsRestoreNormalScrolling() throws {
        var s = Strip(viewport: viewport)
        #expect(s.layout().isEmpty)
        s.append(WindowID(1), width: .fixed(500))
        let centered = s.layout()
        s.append(WindowID(2), width: .fixed(500))
        #expect(try #require(s.layout().first).frame.x == viewport.x + s.config.gap)
        s.append(WindowID(3), width: .fixed(500))
        s.focusLast()
        #expect(s.viewOffset > 0)
        s.remove(WindowID(1)); s.remove(WindowID(2))
        let remaining = try #require(s.layout(offset: 400).first)
        #expect(remaining.frame == centered.first?.frame)
        #expect(remaining.visibility == .visible)
    }

    @Test func modeAppliesToEachScreenAndNewScreens() throws {
        let a = Display(id: "a", frame: viewport)
        let b = Display(id: "b", frame: Rect(x: 0, y: 0, width: 1000, height: 700))
        var d = DisplayStrips(displays: [a, b])
        d.setPolicy(mode: .tiling, rules: [:], bundles: [:])
        d.insert(WindowID(1), on: "a", width: .fixed(400))
        d.insert(WindowID(2), on: "b", width: .fixed(400))
        // 平铺模式：每屏只有一个窗口 → 居中。
        for display in [a, b] {
            let p = try #require(d.layout().first { d.displayID(for: $0.window) == display.id })
            #expect(p.frame.midX == display.viewport.midX)
        }
        // 切到居中模式：仍然居中，但不再占用条带。
        d.setPolicy(mode: .centered, rules: [:], bundles: [:])
        #expect(d.strips["a"]?.isEmpty == true)
        #expect(d.strips["b"]?.isEmpty == true)
        // 后面接入的屏沿用当前模式。
        let c = Display(id: "c", frame: Rect(x: 1100, y: 0, width: 1000, height: 700))
        d.updateDisplays([a, b, c])
        #expect(d.strips["c"]?.config.centerSingleWindow == false, "居中模式下新屏不用单窗口居中")
        d.insert(WindowID(3), on: "c", width: .fixed(400))
        let p = try #require(d.layout().first { $0.window == WindowID(3) })
        #expect(p.frame.midX == c.viewport.midX)
        #expect(p.frame.width == c.viewport.width * StripConfig.centeredWidthRatio)
    }

    @Test func disabledConfigUsesNormalLayout() throws {
        var s = Strip(viewport: viewport, config: StripConfig(centerSingleWindow: false))
        s.append(WindowID(1))
        #expect(try #require(s.layout().first).frame.x == viewport.x + s.config.gap)
    }
}
