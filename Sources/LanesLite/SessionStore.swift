#if os(macOS)
import Foundation
import StripCore

/// 只在 App 正常运行时访问 Application Support，构建与测试不会创建真实会话。
final class SessionStore {
    let url: URL
    init(url: URL? = nil) {
        self.url = url ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LanesLite/session.json")
    }

    func load() -> Session? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do { return try Session.decode(Data(contentsOf: url)) }
        catch { NSLog("LanesLite: 会话读取失败，使用当前窗口顺序：\(error)"); return nil }
    }

    func save(_ session: Session) {
        do {
            let data = try session.encode()
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch { NSLog("LanesLite: 会话保存失败：\(error)") }
    }
}
#endif
