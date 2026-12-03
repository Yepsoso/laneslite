import Foundation
import Testing
@testable import StripCore

struct SessionTests {
    let a = WindowIdentity(bundleID: "app.a", title: "Document")
    let b = WindowIdentity(bundleID: "app.b", title: "Document")
    let display = Display(id: "screen", frame: Rect(x: 0, y: 0, width: 1200, height: 800))

    func session(_ columns: [SessionColumn], screen: String = "screen") -> Session {
        Session(strips: [SessionStrip(displayID: screen, columns: columns)])
    }
    func live(_ n: Int, _ identity: WindowIdentity?, screen: String = "screen") -> SessionWindow {
        SessionWindow(window: WindowID(n), identity: identity, displayID: screen)
    }

    @Test func JSONRoundTripPreservesWidthsAndOrder() throws {
        let original = session([SessionColumn(identity: b, width: .fixed(640)),
                                SessionColumn(identity: a, width: .proportion(0.7))])
        let decoded = try Session.decode(original.encode())
        #expect(decoded == original)
        let d = decoded.restore(displays: [display], windows: [live(1, a), live(2, b)])
        #expect(d.activeStrip?.columns.map(\.window) == [WindowID(2), WindowID(1)])
        #expect(d.activeStrip?.columns.map(\.width) == [.fixed(640), .proportion(0.7)])
    }

    @Test func exactBundleAndTitleMatching() {
        let changedTitle = WindowIdentity(bundleID: "app.a", title: "Other")
        let saved = session([SessionColumn(identity: a, width: .fixed(600))])
        let d = saved.restore(displays: [display], windows: [live(1, b), live(2, changedTitle), live(3, a)])
        #expect(d.activeStrip?.columns.map(\.window) == [WindowID(3), WindowID(1), WindowID(2)])
        #expect(d.activeStrip?.columns[1].width == StripConfig().defaultWidth)
    }

    @Test func duplicateTitlesMatchOneToOne() {
        let saved = session([SessionColumn(identity: a, width: .fixed(400)),
                             SessionColumn(identity: a, width: .fixed(600)),
                             SessionColumn(identity: a, width: .fixed(800))])
        let d = saved.restore(displays: [display], windows: [live(1, a), live(2, a), live(3, nil)])
        #expect(d.activeStrip?.count == 3)
        #expect(d.activeStrip?.columns.map(\.width) == [.fixed(400), .fixed(600), StripConfig().defaultWidth])
    }

    @Test func absentScreenFallsBackWithoutDroppingWindow() {
        let saved = session([SessionColumn(identity: a, width: .fixed(550))], screen: "unplugged")
        let d = saved.restore(displays: [display], windows: [live(1, a)])
        #expect(d.displayID(for: WindowID(1)) == "screen")
        #expect(d.activeStrip?.columns.first?.width == .fixed(550))
    }

    @Test func restoreRetainsScreenMembershipAndCapture() {
        let second = Display(id: "second", frame: Rect(x: 1200, y: 0, width: 1000, height: 800))
        let saved = session([SessionColumn(identity: a, width: .proportion(0.6))], screen: "second")
        let d = saved.restore(displays: [display, second], windows: [live(1, a), live(2, b)])
        #expect(d.displayID(for: WindowID(1)) == "second")
        #expect(d.displayID(for: WindowID(2)) == "screen")
        let captured = Session.capture(d, identities: [WindowID(1): a, WindowID(2): b])
        #expect(captured.strips[1].columns == saved.strips[0].columns)
    }

    @Test func noMatchingWindowsAndMissingIdentityAreSafe() {
        let saved = session([SessionColumn(identity: a, width: .fixed(500))])
        #expect(saved.restore(displays: [display], windows: []).layout().isEmpty)
        let d = saved.restore(displays: [display], windows: [live(1, nil)])
        #expect(d.layout().count == 1)
        #expect(Session.capture(d, identities: [:]).strips[0].columns.isEmpty)
    }

    @Test func rejectsCorruptAndUnsupportedData() throws {
        #expect(throws: (any Error).self) { try Session.decode(Data("invalid".utf8)) }
        var saved = session([])
        saved.version = 99
        let bytes = try JSONEncoder().encode(saved)
        #expect(throws: Session.ValidationError.self) { try Session.decode(bytes) }
    }

    @Test func rejectsInvalidWidthsAndDuplicateScreens() throws {
        for width in [ColumnWidth.fixed(-1), .fixed(0), .proportion(-0.5), .fixed(.infinity)] {
            let saved = session([SessionColumn(identity: a, width: width)])
            #expect(throws: (any Error).self) { try saved.encode() }
        }
        let duplicate = Session(strips: [SessionStrip(displayID: "screen", columns: []),
                                         SessionStrip(displayID: "screen", columns: [])])
        let bytes = try JSONEncoder().encode(duplicate)
        #expect(throws: Session.ValidationError.self) { try Session.decode(bytes) }
    }
}
