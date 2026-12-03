import Testing
@testable import StripCore

struct DisplayStripsTests {
    let left = Display(id: "left", frame: Rect(x: -1000, y: 0, width: 1000, height: 800))
    let right = Display(id: "right", frame: Rect(x: 0, y: 0, width: 1600, height: 900))

    @Test func independentFocusAndScroll() {
        var d = DisplayStrips(displays: [right, left])
        for i in 1...5 { d.insert(WindowID(i), on: "left", focus: true) }
        let offset = d.strips["left"]?.viewOffset
        d.insert(WindowID(6), on: "right", focus: true)
        #expect(d.activeID == "right")
        #expect(d.strips["left"]?.count == 5)
        #expect(d.strips["left"]?.viewOffset == offset)
        #expect(d.strips["right"]?.viewOffset == 0)
        #expect(d.layout().count == 6)
    }

    @Test func screenMovementKeepsWidthAndStopsAtEnds() {
        var d = DisplayStrips(displays: [right, left])
        d.insert(WindowID(1), on: "left", width: .fixed(630), focus: true)
        let atStart = d.moveFocusedScreen(by: -1)
        #expect(!atStart)
        let moved = d.moveFocusedScreen(by: 1)
        #expect(moved)
        #expect(d.activeID == "right")
        #expect(d.strips["left"]?.isEmpty == true)
        #expect(d.strips["right"]?.columns.first?.width == .fixed(630))
        let atEnd = d.moveFocusedScreen(by: 1)
        #expect(!atEnd)
        #expect(d.layout().count == 1)
    }

    @Test func screenSelectionUsesAreaThenDistance() {
        let d = DisplayStrips(displays: [left, right])
        #expect(d.displayID(for: Rect(x: -200, y: 0, width: 700, height: 500)) == "right")
        #expect(d.displayID(for: Rect(x: -3000, y: 0, width: 200, height: 200)) == "left")
    }

    @Test func unplugMigratesOrderWidthAndFocus() {
        var d = DisplayStrips(displays: [left, right])
        d.insert(WindowID(1), on: "right", append: true)
        d.insert(WindowID(2), on: "left", width: .fixed(400), append: true)
        d.insert(WindowID(3), on: "left", width: .proportion(0.7), append: true)
        d.focus(WindowID(3))
        d.updateDisplays([right])
        #expect(d.strips["left"] == nil)
        #expect(d.strips["right"]?.columns.map(\.window) == [WindowID(1), WindowID(2), WindowID(3)])
        #expect(d.strips["right"]?.columns.last?.width == .proportion(0.7))
        #expect(d.activeStrip?.focusedWindow == WindowID(3))
        #expect(d.activeStrip?.isFullyVisible(2) == true)
        d.updateDisplays([left, right])
        #expect(d.strips["left"]?.isEmpty == true)
        #expect(d.layout().count == 3)
    }

    @Test func resolutionChangeAndTemporaryNoDisplaysKeepState() {
        var d = DisplayStrips(displays: [right])
        for i in 1...5 { d.insert(WindowID(i), on: "right", focus: true) }
        d.updateDisplays([])
        #expect(d.layout().count == 5)
        d.updateDisplays([Display(id: "right", frame: Rect(x: 0, y: -500, width: 800, height: 600))])
        #expect(d.activeStrip?.viewport.width == 800)
        #expect(d.activeStrip?.isFullyVisible(4) == true)
    }

    @Test func duplicateInsertAndInactiveRemoval() {
        var d = DisplayStrips(displays: [left, right])
        d.insert(WindowID(1), on: "left")
        d.insert(WindowID(1), on: "right")
        d.insert(WindowID(2), on: "right", focus: true)
        d.remove(WindowID(1))
        #expect(d.layout().map(\.window) == [WindowID(2)])
        #expect(d.activeID == "right")
    }

    @Test func stackedScreensHaveStableOrdering() {
        let top = Display(id: "top", frame: Rect(x: 0, y: -900, width: 1600, height: 900))
        let d = DisplayStrips(displays: [right, top, right])
        #expect(d.displays.map(\.id) == ["top", "right"])
    }
    @Test func parkingAvoidsAdjacentDisplayAndPartialSpill() {
        var d = DisplayStrips(displays: [left, right], config: StripConfig(gap: 0, minColumnWidth: 50))
        for n in 1...5 { d.insert(WindowID(n), on: "right", append: true) }
        d.focus(WindowID(5))
        let parked = d.layout().first { $0.window == WindowID(1) }
        #expect(parked?.visibility == .parkedLeft)
        #expect((parked?.frame.minX ?? -1) >= 0, "左侧有邻屏，改停右侧")
        d.activeStrip?.scroll(by: -200)
        #expect(d.layout().filter { $0.visibility == .partial }.allSatisfy { $0.frame.minX >= 0 })
    }

    @Test func middleDisplayParksAtBottomWhenBothSidesOccupied() {
        let third = Display(id: "third", frame: Rect(x: 1600, y: 0, width: 1600, height: 900))
        var d = DisplayStrips(displays: [left, right, third])
        for n in 1...5 { d.insert(WindowID(n), on: "right", append: true) }
        d.focus(WindowID(5))
        let parked = d.layout().first { $0.window == WindowID(1) }
        #expect(parked?.frame.y == 899)
    }

    @Test func acceptedMinimumWidthIsStoredAndRelayoutKeepsFocusVisible() {
        var d = DisplayStrips(displays: [right])
        d.insert(WindowID(1), on: "right", width: .fixed(300), focus: true)
        let changed = d.reconcileWidth(for: WindowID(1), actual: 600)
        #expect(changed)
        #expect(d.activeStrip?.columns[0].width == .fixed(600))
        let again = d.reconcileWidth(for: WindowID(1), actual: 600)
        let invalid = d.reconcileWidth(for: WindowID(1), actual: .infinity)
        let smaller = d.reconcileWidth(for: WindowID(1), actual: 200)
        #expect(!again && !invalid && !smaller)
    }
}
