import Foundation

/// 不保存 PID/AX 引用：下次启动只用 bundleID + 完整窗口标题匹配。
public struct WindowIdentity: Codable, Equatable, Sendable {
    public var bundleID: String
    public var title: String
    public init(bundleID: String, title: String) { self.bundleID = bundleID; self.title = title }
}

public struct SessionColumn: Codable, Equatable, Sendable {
    public var identity: WindowIdentity
    public var width: ColumnWidth
    public init(identity: WindowIdentity, width: ColumnWidth) { self.identity = identity; self.width = width }
}

public struct SessionStrip: Codable, Equatable, Sendable {
    public var displayID: String
    public var columns: [SessionColumn]
    public init(displayID: String, columns: [SessionColumn]) { self.displayID = displayID; self.columns = columns }
}

public struct SessionWindow: Sendable {
    public var window: WindowID
    public var identity: WindowIdentity?
    public var displayID: String?
    public init(window: WindowID, identity: WindowIdentity?, displayID: String?) {
        self.window = window; self.identity = identity; self.displayID = displayID
    }
}

public struct Session: Codable, Equatable, Sendable {
    public var version: Int = 1
    public var strips: [SessionStrip]
    public init(strips: [SessionStrip]) { self.strips = strips }

    public enum ValidationError: Error { case unsupportedVersion, invalidContent }

    public static func decode(_ data: Data) throws -> Session {
        let session = try JSONDecoder().decode(Session.self, from: data)
        try session.validate()
        return session
    }

    public func encode() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    private func validate() throws {
        guard version == 1 else { throw ValidationError.unsupportedVersion }
        var ids = Set<String>()
        for strip in strips {
            guard !strip.displayID.isEmpty, ids.insert(strip.displayID).inserted else {
                throw ValidationError.invalidContent
            }
            for column in strip.columns {
                let width: Double
                switch column.width { case .fixed(let n), .proportion(let n): width = n }
                guard width.isFinite, width > 0, !column.identity.bundleID.isEmpty else {
                    throw ValidationError.invalidContent
                }
            }
        }
    }

    public static func capture(_ desktop: DisplayStrips, identities: [WindowID: WindowIdentity]) -> Session {
        Session(strips: desktop.displays.map { display in
            SessionStrip(displayID: display.id, columns: desktop.columns(on: display.id).compactMap { column in
                guard let identity = identities[column.window] else { return nil }
                return SessionColumn(identity: identity, width: column.width)
            })
        })
    }

    /// 同标题多窗口按传入顺序一对一匹配，绝不重复使用一个窗口；未匹配窗口追加。
    /// 保存的屏不在时，回落到窗口当前所在屏。不会启动 App 或重新打开已关闭的窗口。
    /// - Parameter mode: 恢复时直接按哪种模式摆放；随后 App 还会用当前策略再调一次。
    public func restore(displays: [Display], windows: [SessionWindow], config: StripConfig = StripConfig(),
                        mode: LayoutMode = .tiling) -> DisplayStrips {
        var desktop = DisplayStrips(displays: displays, config: config, mode: mode)
        var remaining = windows
        for saved in strips {
            for column in saved.columns {
                guard let index = remaining.firstIndex(where: { $0.identity == column.identity }) else { continue }
                let live = remaining.remove(at: index)
                let target = displays.contains { $0.id == saved.displayID } ? saved.displayID : live.displayID
                desktop.insert(live.window, on: target, width: column.width, append: true)
            }
        }
        for live in remaining { desktop.insert(live.window, on: live.displayID, append: true) }
        return desktop
    }
}
