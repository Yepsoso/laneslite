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
        var probe = TilePair()
        probe.assign(WindowID(1), to: 0)
        probe.assign(WindowID(2), to: 1)
        let targets = probe.frames(in: viewport)
        for occupied in 0...1 {
            for incoming in [WindowID(1), WindowID(3)] {
                var pair = TilePair()
                pair.assign(WindowID(1), to: 1 - occupied)
                pair.assign(WindowID(2), to: occupied)
                // 旧窗口仅伸入空侧一点，仍然留在内部槽位记录中。
                let partial = Rect(x: occupied == 1 ? -650 : 1380, y: 100,
                                   width: 720, height: 600)
                pair.reconcile(current: [WindowID(1): partial, WindowID(2): targets[occupied]],
                               targets: targets)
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
        let targets = pair.frames(in: viewport)
        // 隐藏、最小化、全屏或不可读取的窗口都不提供可用 frame。
        pair.reconcile(current: [WindowID(2): targets[1]], targets: targets)
        pair.focus(WindowID(3))
        #expect(pair.slots == [WindowID(3), WindowID(2)])
    }

    @Test func alignedWindowsSurviveReconciliationWithRounding() {
        let viewport = Rect(x: -1920, y: -400, width: 1920, height: 1055)
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0)
        pair.assign(WindowID(2), to: 1)
        let targets = pair.frames(in: viewport)
        var rounded = targets[0]
        rounded.x += 1
        rounded.height -= 2
        pair.reconcile(current: [WindowID(1): rounded, WindowID(2): targets[1]], targets: targets)
        pair.focus(WindowID(3))
        #expect(pair.slots == [WindowID(1), WindowID(3)])
    }

    @Test func centeredOverlapIsNotAnAlignedTile() {
        let viewport = Rect(x: 0, y: 0, width: 1440, height: 900)
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0)
        pair.assign(WindowID(2), to: 1)
        let centered = Rect(x: 180, y: 0, width: 1080, height: 900)
        #expect(pair.frames(in: viewport).allSatisfy { !TilePair.matches(centered, $0) })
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

    // MARK: - 两侧各记各的宽度

    @Test func eachSideKeepsItsOwnWidth() {
        let viewport = Rect(x: 0, y: 0, width: 1200, height: 800)
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0, width: .narrow)
        pair.assign(WindowID(2), to: 1, width: .wide)
        let frames = pair.frames(in: viewport)
        #expect(abs(frames[0].width - 400) < 0.001, "窄：1/3 屏宽")
        #expect(abs(frames[1].width - 800) < 0.001, "宽：2/3 屏宽")
        #expect(frames[0].x == viewport.x, "左窗贴左边")
        #expect(abs(frames[1].maxX - viewport.maxX) < 0.001, "右窗贴右边")
    }

    @Test func twoNarrowSidesLeaveTheMiddleFree() {
        let viewport = Rect(x: 0, y: 0, width: 1200, height: 800)
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0, width: .narrow)
        pair.assign(WindowID(2), to: 1, width: .narrow)
        let frames = pair.frames(in: viewport)
        #expect(abs(frames[0].width - 400) < 0.001)
        #expect(abs(frames[1].width - 400) < 0.001)
        #expect(frames[1].minX - frames[0].maxX > 390, "中间空出三分之一，留给居中浮层")
    }

    /// 两侧都是宽（2/3 屏宽）时加起来放不下，按比例缩到刚好放得下。
    @Test func twoWideSidesScaleDownToFit() {
        let viewport = Rect(x: 0, y: 0, width: 1200, height: 800)
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0, width: .wide)
        pair.assign(WindowID(2), to: 1, width: .wide)
        let frames = pair.frames(in: viewport, gap: 8)
        #expect(frames[0].maxX <= frames[1].minX, "两窗不重叠")
        #expect(abs(frames[1].maxX - viewport.maxX) < 0.001, "右窗仍然贴右边")
        #expect(abs(frames[0].width - frames[1].width) < 0.001, "按比例缩放，两边一样宽")
    }

    @Test func vacantSideDoesNotShrinkTheOtherOne() {
        let viewport = Rect(x: 0, y: 0, width: 1200, height: 800)
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0, width: .medium)
        let frames = pair.frames(in: viewport, gap: 8)
        #expect(abs(frames[0].width - 600) < 0.001, "只有一侧有窗口时不缩放")
    }

    /// 宽度档位一换，位置就变了；正在占位的窗口不能因此被当成「被挪走」。
    @Test func changingTheWidthKeepsTheWindowInItsSlot() {
        let viewport = Rect(x: 0, y: 0, width: 1200, height: 800)
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0, width: .medium)
        pair.assign(WindowID(2), to: 1, width: .medium)
        let old = pair.frames(in: viewport, gap: 8)
        // 换成窄：目标位置变了，窗口还在原来那条缝附近，仍算占位。
        pair.setWidth(.narrow, for: 0)
        let targets = pair.frames(in: viewport, gap: 8)
        pair.reconcile(current: [WindowID(1): old[0], WindowID(2): old[1]], targets: targets)
        #expect(pair.slots == [WindowID(1), WindowID(2)], "换宽度不该把窗口踢出槽位")
    }

    /// 两侧在不同屏幕时，各按自己那块屏算宽度。
    @Test func sidesOnDifferentScreensUseTheirOwnWidth() {
        let left = Rect(x: 0, y: 0, width: 1000, height: 800)
        let right = Rect(x: 1000, y: 0, width: 2000, height: 800)
        var pair = TilePair()
        pair.assign(WindowID(1), to: 0, width: .narrow, displayID: "a")
        pair.assign(WindowID(2), to: 1, width: .narrow, displayID: "b")
        let frames = pair.frames(in: [left, right], gap: 8)
        #expect(abs(frames[0].width - 1000.0 / 3) < 0.001, "左窗按左屏算")
        #expect(abs(frames[1].width - 2000.0 / 3) < 0.001, "右窗按右屏算")
        #expect(abs(frames[1].maxX - right.maxX) < 0.001, "右窗贴右屏右边")
    }
}
