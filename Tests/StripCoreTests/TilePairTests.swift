import Testing
@testable import StripCore

struct TilePairTests {
    @Test func replacesOnlySelectedSide() {
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0)
        pair.assign(WindowID(2), to: 1)
        pair.focus(WindowID(1))
        pair.focus(WindowID(3))
        #expect(pair.slots == [WindowID(3), WindowID(2)])
        pair.focus(WindowID(2))
        pair.focus(WindowID(4))
        #expect(pair.slots == [WindowID(3), WindowID(4)])
    }
    @Test func fillsVacantSideBeforeReplacingSelectedSide() {
        for occupied in 0...1 {
            var pair = TilePair()
            pair.assign(WindowID(1), to: occupied)
            pair.focus(WindowID(2))
            #expect(pair.slots[occupied] == WindowID(1))
            #expect(pair.slots[1 - occupied] == WindowID(2))
            #expect(pair.selected == 1 - occupied)
            pair.focus(WindowID(3))
            #expect(pair.slots[occupied] == WindowID(1))
            #expect(pair.slots[1 - occupied] == WindowID(3))
        }
    }
    @Test func fillsSideVacatedByClosedWindow() {
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0)
        pair.assign(WindowID(2), to: 1)
        pair.remove(WindowID(1))
        pair.focus(WindowID(3))
        #expect(pair.slots == [WindowID(3), WindowID(2)])
        #expect(pair.selected == 0)
    }
    @Test func focusingExistingWindowDoesNotFillEmptySide() {
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0)
        pair.focus(WindowID(1))
        #expect(pair.slots == [WindowID(1), nil])
    }
    @Test func partialOverlapDoesNotOccupyVacantSide() {
        let viewport = Rect(x: 0, y: 25, width: 1440, height: 875)
        let targets = TilePair.frames(in: viewport)
        for occupied in 0...1 {
            for incoming in [WindowID(1), WindowID(3)] {
                var pair = TilePair()
                pair.assign(WindowID(1), to: 1 - occupied)
                pair.assign(WindowID(2), to: occupied)
                // 旧窗口仅伸入空侧一点，仍然留在内部槽位记录中。
                let partial = Rect(x: occupied == 1 ? -650 : 1380, y: 100,
                                   width: 720, height: 600)
                pair.reconcile(frames: [WindowID(1): partial, WindowID(2): targets[occupied]],
                               viewport: viewport)
                pair.focus(incoming)
                #expect(pair.slots[occupied] == WindowID(2))
                #expect(pair.slots[1 - occupied] == incoming)
            }
        }
    }

    @Test func unavailableWindowVacatesItsSide() {
        let viewport = Rect(x: 0, y: 0, width: 1440, height: 900)
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0)
        pair.assign(WindowID(2), to: 1)
        // 隐藏、最小化、全屏或不可读取的窗口都不提供可用 frame。
        pair.reconcile(frames: [WindowID(2): TilePair.frames(in: viewport)[1]], viewport: viewport)
        pair.focus(WindowID(3))
        #expect(pair.slots == [WindowID(3), WindowID(2)])
    }

    @Test func alignedWindowsSurviveReconciliationWithRounding() {
        let viewport = Rect(x: -1920, y: -400, width: 1920, height: 1055)
        let targets = TilePair.frames(in: viewport)
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0)
        pair.assign(WindowID(2), to: 1)
        var rounded = targets[0]
        rounded.x += 1
        rounded.height -= 2
        pair.reconcile(frames: [WindowID(1): rounded, WindowID(2): targets[1]], viewport: viewport)
        pair.focus(WindowID(3))
        #expect(pair.slots == [WindowID(1), WindowID(3)])
    }

    @Test func centeredOverlapIsNotAnAlignedTile() {
        let viewport = Rect(x: 0, y: 0, width: 1440, height: 900)
        let centered = Rect(x: 180, y: 0, width: 1080, height: 900)
        #expect(TilePair.frames(in: viewport).allSatisfy { !TilePair.matches(centered, $0) })
    }

    @Test func selectingExistingWindowSwapsWithoutDuplicates() {
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0)
        pair.assign(WindowID(2), to: 1)
        pair.assign(WindowID(1), to: 1)
        #expect(pair.slots == [WindowID(2), WindowID(1)])
        pair.remove(WindowID(1))
        #expect(pair.slots == [WindowID(2), nil])
    }

    @Test func emptyOnlyWhenBothSidesAreVacant() {
        var pair = TilePair()
        #expect(pair.isEmpty)
        pair.assign(WindowID(1), to: 0)
        #expect(!pair.isEmpty)
        pair.remove(WindowID(1))
        #expect(pair.isEmpty)
    }
}
