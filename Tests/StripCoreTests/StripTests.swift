import Testing
@testable import StripCore

struct StripTests {
    /// 1000×800 的视口，gap=0 便于心算；比例宽度 0.5 => 500 点。
    func makeStrip(gap: Double = 0, mode: CenterMode = .never, focusNew: Bool = true) -> Strip {
        Strip(viewport: Rect(x: 0, y: 25, width: 1000, height: 800),
              config: StripConfig(gap: gap, defaultWidth: .proportion(0.5), centerMode: mode, focusNewWindows: focusNew, minColumnWidth: 50))
    }

    func w(_ n: Int) -> WindowID { WindowID(n) }

    // MARK: 插入

    @Test func testNewWindowInsertsRightOfFocusedAndTakesFocus() {
        var s = makeStrip()
        s.insert(w(1)); s.insert(w(2)); s.insert(w(3))
        #expect(s.columns.map(\.window) == [w(1), w(2), w(3)])
        #expect(s.focusedWindow == w(3))

        s.focus(window: w(1))
        s.insert(w(4))
        #expect(s.columns.map(\.window) == [w(1), w(4), w(2), w(3)], "新窗口应插在焦点列右侧")
        #expect(s.focusedWindow == w(4))
    }

    @Test func testBackgroundWindowDoesNotStealFocus() {
        var s = makeStrip()
        s.insert(w(1)); s.insert(w(2))
        s.insert(w(3), focus: false)
        #expect(s.focusedWindow == w(2))
        #expect(s.columns.map(\.window) == [w(1), w(2), w(3)])
    }

    @Test func testDuplicateInsertIsIgnored() {
        var s = makeStrip()
        s.insert(w(1)); s.insert(w(1))
        #expect(s.count == 1)
    }

    @Test func testOpeningWindowsNeverShrinksOthers() {
        var s = makeStrip()
        for i in 1...6 { s.insert(w(i)) }
        #expect(s.layout().allSatisfy { $0.frame.width == 500 }, "窗口不随数量变窄")
        #expect(s.contentWidth == 3000)
    }

    // MARK: 焦点 & 滚动（never 模式）

    @Test func testFocusRightScrollsMinimally() {
        var s = makeStrip()
        s.append(w(1)); s.append(w(2)); s.append(w(3))
        #expect(s.focusedWindow == w(1))
        #expect(s.viewOffset == 0)

        s.focusRight()                    // 第 2 列 [500,1000) 已可见，不滚
        #expect(s.viewOffset == 0)
        s.focusRight()                    // 第 3 列 [1000,1500) 滑到右边缘
        #expect(s.viewOffset == 500)
        let atEnd = s.focusRight()
        #expect(!atEnd, "到头了")
        s.focusLeft()                     // 第 2 列 [500,1000) 在 [500,1500) 内，不滚
        #expect(s.viewOffset == 500)
        s.focusLeft()                     // 第 1 列滑到左边缘
        #expect(s.viewOffset == 0)
    }

    @Test func testGapsAreRespected() {
        var s = makeStrip(gap: 10)
        s.append(w(1)); s.append(w(2)); s.append(w(3))
        // 比例宽度扣除间距：0.5*(1000-10)-10 = 485
        #expect(s.width(at: 0) == 485)
        #expect(s.columnX(1) == 10 + 485 + 10)
        // 两个 0.5 列正好铺满一屏：10+485+10+485+10 = 1000
        #expect(s.isFullyVisible(1))
        s.focusRight(); s.focusRight()
        #expect(s.viewOffset == s.columnX(2) + 485 + 10 - 1000)
    }

    @Test func testCenterAlways() {
        var s = makeStrip(mode: .always)
        s.append(w(1)); s.append(w(2)); s.append(w(3)); s.append(w(4))
        s.focus(index: 2)                 // 第 3 列中心 1250 → offset 750
        #expect(s.viewOffset == 750)
        s.focus(index: 0)                 // 居中会小于 0，被夹到 0
        #expect(s.viewOffset == 0)
    }

    @Test func testCenterAlwaysIncludingEdges() {
        var s = makeStrip(mode: .alwaysIncludingEdges)
        s.append(w(1)); s.append(w(2)); s.append(w(3)); s.append(w(4))
        s.focus(index: 2)                 // 第 3 列中心 1250 → offset 750
        #expect(s.viewOffset == 750)
        s.focus(index: 0)                 // 首列居中，允许左侧露出空白
        #expect(s.viewOffset == -250)
        s.focus(index: 3)                 // 尾列居中，允许右侧露出空白
        #expect(s.viewOffset == 1250)
    }

    @Test func testCenterOnOverflow() {
        var s = Strip(viewport: Rect(x: 0, y: 0, width: 1000, height: 800),
                      config: StripConfig(gap: 0, defaultWidth: .proportion(0.4), centerMode: .onOverflow, minColumnWidth: 50))
        for i in 1...5 { s.append(w(i)) }  // 每列 400
        s.focus(index: 1)                 // [400,800) 与第 0 列一起放得下 → 不滚
        #expect(s.viewOffset == 0)
        s.focus(index: 3)                 // 与第 1 列放不下 → 居中：1200+200-500 = 900
        #expect(s.viewOffset == 900)
    }

    @Test func testScrollAndSnap() {
        var s = makeStrip()
        for i in 1...4 { s.append(w(i)) }
        s.scroll(by: 10_000)
        #expect(s.viewOffset == s.maxOffset, "滚动被夹在条带范围内")
        s.scroll(by: -10_000)
        #expect(s.viewOffset == 0)

        s.scroll(by: 620)                 // 视口中心 1120 → 最近的是第 3 列（中心 1250）
        let snapped = s.snapToNearest()
        #expect(snapped == w(3))
        #expect(s.focusedWindow == w(3))
        #expect(s.isFullyVisible(2))
    }

    // MARK: 删除

    @Test func testRemoveFocusedMovesFocusLeft() {
        var s = makeStrip()
        for i in 1...3 { s.append(w(i)) }
        s.focus(index: 2)
        s.remove(w(3))
        #expect(s.focusedWindow == w(2))
        #expect(s.viewOffset == 0, "条带变短后偏移被夹回")
        s.remove(w(1))
        #expect(s.focusedWindow == w(2))
        s.remove(w(2))
        #expect(s.focusedWindow == nil)
        #expect(s.isEmpty)
    }

    @Test func testRemoveNonFocusedLeftOfFocusKeepsFocus() {
        var s = makeStrip()
        for i in 1...3 { s.append(w(i)) }
        s.focus(index: 2)
        s.remove(w(1))
        #expect(s.focusedWindow == w(3))
        #expect(s.focusedIndex == 1)
    }

    // MARK: 移动 & 宽度

    @Test func testMoveFocused() {
        var s = makeStrip()
        for i in 1...3 { s.append(w(i)) }
        let moved = s.moveFocusedRight()
        #expect(moved)
        #expect(s.columns.map(\.window) == [w(2), w(1), w(3)])
        #expect(s.focusedWindow == w(1))
        #expect(!(s.moveFocusedLeft() && s.moveFocusedLeft()))
        #expect(s.columns.first?.window == w(1))
    }

    @Test func testCycleWidth() {
        var s = makeStrip()
        s.append(w(1))
        s.cycleFocusedWidth()             // 0.5 → 2/3
        #expect(s.columns[0].width == .proportion(2.0 / 3.0))
        s.cycleFocusedWidth()             // 2/3 → 1/3（循环）
        #expect(s.columns[0].width == .proportion(1.0 / 3.0))
        s.setWidth(.fixed(700), for: w(1))
        s.cycleFocusedWidth()             // 0.7 → 回到第一个
        #expect(s.columns[0].width == .proportion(1.0 / 3.0))
    }

    @Test func testWidthClampedToViewport() {
        var s = makeStrip(gap: 10)
        s.append(w(1), width: .fixed(5000))
        #expect(s.width(at: 0) == 980)
    }

    // MARK: 布局 / 屏外停靠

    @Test func testLayoutParksOffscreenWindowsWithSliver() {
        var s = Strip(viewport: Rect(x: 100, y: 25, width: 1000, height: 800),
                      config: StripConfig(gap: 0, defaultWidth: .proportion(0.5), parking: ParkingStyle(sliver: 2), minColumnWidth: 50))
        for i in 1...5 { s.append(w(i)) }
        s.focus(index: 3)                 // offset = 2000-1000 = 1000，可见第 3、4 列
        let p = s.layout()
        #expect(p.map(\.visibility) == [.parkedLeft, .parkedLeft, .visible, .visible, .parkedRight])
        #expect(p[0].frame.x == 100 - 500 + 2)
        #expect(p[2].frame.x == 100)
        #expect(p[3].frame.x == 600)
        #expect(p[4].frame.x == 1100 - 2)
        #expect(p[3].isFocused)
        #expect(p.allSatisfy { $0.frame.y == 25 && $0.frame.height == 800 })
    }

    @Test func testLayoutPartialVisibility() {
        var s = makeStrip()
        for i in 1...3 { s.append(w(i)) }
        s.scroll(by: 250)
        let p = s.layout()
        #expect(p.map(\.visibility) == [.partial, .visible, .partial])
        #expect(p[0].frame.x == -250)
    }

    @Test func testViewportChangeKeepsFocusVisible() {
        var s = makeStrip()
        for i in 1...4 { s.append(w(i)) }
        s.focusLast()
        s.setViewport(Rect(x: 0, y: 0, width: 1600, height: 900))
        #expect(s.isFullyVisible(3))
        #expect(s.positionLabel == "4/4")
    }
    @Test func testTinyViewportAndParkingAlwaysLeaveAnEdge() {
        var s = Strip(viewport: Rect(x: 0, y: 0, width: 100, height: 100),
                      config: StripConfig(gap: 0, parking: ParkingStyle(sliver: 0)))
        for n in 1...4 { s.append(w(n)) }
        #expect(s.width(at: 0) == 100)
        s.focusLast()
        #expect(s.layout()[0].frame.maxX == 1)
    }

    @Test func testRefocusingSameWindowAfterScrollRevealsIt() {
        var s = makeStrip()
        for n in 1...4 { s.append(w(n)) }
        s.scroll(by: 1000)
        s.focus(window: w(1))
        #expect(s.viewOffset == 0)
    }
}
