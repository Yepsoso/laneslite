import Testing
@testable import StripCore

/// 混合模式下手动拖动窗口后，取最相近预设的判定。
struct MixedSnapTests {
    let viewport = Rect(x: 0, y: 0, width: 1600, height: 1000)

    @Test func flushLeftGoesToTheLeftSlot() throws {
        let frame = Rect(x: 0, y: 0, width: 533, height: 1000)
        let placement = try #require(MixedSnap.nearest(to: frame, in: viewport))
        #expect(placement.slot == .left)
        #expect(placement.width == .narrow)
    }

    @Test func flushRightGoesToTheRightSlot() throws {
        let frame = Rect(x: 1067, y: 0, width: 533, height: 1000)
        let placement = try #require(MixedSnap.nearest(to: frame, in: viewport))
        #expect(placement.slot == .right)
        #expect(placement.width == .narrow)
    }

    @Test func centeredGoesToTheCenterLayer() throws {
        let frame = Rect(x: 400, y: 0, width: 800, height: 1000)
        let placement = try #require(MixedSnap.nearest(to: frame, in: viewport))
        #expect(placement.slot == .center)
        #expect(placement.width == .narrow)
    }

    /// 把居中的窗口拖到左边但没改宽度：落点是左槽，宽度跟着刚才那一档。
    @Test func movingToTheLeftKeepsItsWidthTier() throws {
        let frame = Rect(x: 0, y: 0, width: 800, height: 1000)
        let placement = try #require(MixedSnap.nearest(to: frame, in: viewport))
        #expect(placement.slot == .left)
        #expect(placement.width == .medium)
    }

    /// 拖动时顺手改了大小：宽度档位跟着新宽度走。
    @Test func theWidthTierFollowsTheDraggedSize() throws {
        let narrow = try #require(MixedSnap.nearest(to: Rect(x: 0, y: 0, width: 533, height: 1000), in: viewport))
        #expect(narrow.width == .narrow)
        let wide = try #require(MixedSnap.nearest(to: Rect(x: 0, y: 0, width: 1067, height: 1000), in: viewport))
        #expect(wide.width == .wide)
    }

    /// 只改了高度不影响落点。
    @Test func heightDoesNotChangeTheSlot() throws {
        let placement = try #require(MixedSnap.nearest(to: Rect(x: 0, y: 0, width: 533, height: 400), in: viewport))
        #expect(placement.slot == .left)
    }

    /// 落点定了之后，窗口就该摆到那个预设位置上：左槽贴左，右槽贴右，居中居中。
    @Test func thePresetFrameIsTheOneUsed() {
        let left = MixedSnap.frame(.wide, slot: .left, in: viewport)
        #expect(left.minX == viewport.minX)
        #expect(abs(left.width - viewport.width * 2.0 / 3.0) < 0.001)

        let right = MixedSnap.frame(.wide, slot: .right, in: viewport)
        #expect(abs(right.maxX - viewport.maxX) < 0.001)

        let center = MixedSnap.frame(.medium, slot: .center, in: viewport)
        #expect(abs(center.midX - viewport.midX) < 0.001)
        #expect(abs(center.width - viewport.width * 0.75) < 0.001)
    }

    /// 拖到最右边但宽度不够一档时，落点还是右槽。
    @Test func aWindowAtTheRightEdgeGoesRight() throws {
        let placement = try #require(MixedSnap.nearest(to: Rect(x: 1200, y: 0, width: 400, height: 1000), in: viewport))
        #expect(placement.slot == .right)
    }

    /// 屏幕大小不对时算不出预设，直接放弃。
    @Test func anEmptyViewportHasNoPlacement() {
        let broken = Rect(x: 0, y: 0, width: 0, height: 0)
        #expect(MixedSnap.nearest(to: Rect(x: 0, y: 0, width: 400, height: 400), in: broken) == nil)
        #expect(MixedSnap.nearest(to: Rect(x: 0, y: 0, width: 0, height: 400), in: viewport) == nil)
    }

    /// 按下和松开两份位置一比，就知道用户拖的是哪个窗口。
    @Test func theWindowThatMovedIsTheDraggedOne() throws {
        let a = WindowID(1), b = WindowID(2)
        let baseline = [
            a: Rect(x: 400, y: 0, width: 800, height: 1000),
            b: Rect(x: 400, y: 0, width: 800, height: 1000)
        ]
        let current = [
            a: Rect(x: 0, y: 0, width: 800, height: 1000),
            b: Rect(x: 400, y: 0, width: 800, height: 1000)
        ]
        let dragged = try #require(MixedSnap.draggedWindow(baseline: baseline, current: current))
        #expect(dragged.window == a)
        #expect(dragged.frame.minX == 0)
    }

    /// 只改大小也算拖动：用户可能只是想把窗口拉宽。
    @Test func resizingAlsoCountsAsDragging() throws {
        let a = WindowID(1)
        let baseline = [a: Rect(x: 0, y: 0, width: 533, height: 1000)]
        let current = [a: Rect(x: 0, y: 0, width: 1067, height: 1000)]
        let dragged = try #require(MixedSnap.draggedWindow(baseline: baseline, current: current))
        #expect(dragged.window == a)
        #expect(dragged.frame.width == 1067)
    }

    /// 只是点了一下：位置没变，不算拖动。
    @Test func aClickIsNotADrag() {
        let a = WindowID(1)
        let frame = Rect(x: 400, y: 0, width: 800, height: 1000)
        #expect(MixedSnap.draggedWindow(baseline: [a: frame], current: [a: frame]) == nil)
    }

    /// 差一两个点的取整误差不算拖动。
    @Test func aTinyShiftIsNotADrag() {
        let a = WindowID(1)
        let baseline = [a: Rect(x: 400, y: 0, width: 800, height: 1000)]
        let current = [a: Rect(x: 401, y: 0, width: 800, height: 1000)]
        #expect(MixedSnap.draggedWindow(baseline: baseline, current: current) == nil)
    }
}
