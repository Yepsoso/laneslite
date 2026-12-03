// swift-tools-version:5.9
// LanesLite — 滚动平铺窗口管理器 M0 原型
// - StripCore: 纯逻辑（条带模型/布局/焦点/滚动），不依赖 AppKit，Linux/macOS 均可编译与单测
// - LanesLite: macOS 菜单栏 App（AX API + Carbon 热键 + CGEventTap），仅在 macOS 上有实际功能
import PackageDescription
import Foundation

// CommandLineTools 随附 Swift Testing，但部分 SwiftPM 版本漏传宏插件路径。
// 从当前工具链定位，仅为测试目标补充；使用 Xcode 时同样跟随 xcrun 的选择。
var testSettings: [SwiftSetting] = []
var testLinkSettings: [LinkerSetting] = []
#if os(macOS)
let locateSwift = Process()
locateSwift.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
locateSwift.arguments = ["--find", "swiftc"]
let swiftPath = Pipe()
locateSwift.standardOutput = swiftPath
try locateSwift.run()
let compiler = String(decoding: swiftPath.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    .trimmingCharacters(in: .whitespacesAndNewlines)
locateSwift.waitUntilExit()
let plugin = URL(fileURLWithPath: compiler).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("lib/swift/host/plugins/testing/libTestingMacros.dylib").path
if FileManager.default.fileExists(atPath: plugin) {
    testSettings = [.unsafeFlags(["-load-plugin-library", plugin])]
    #if arch(arm64)
    let testTarget = "arm64-apple-macosx14.0"
    #else
    let testTarget = "x86_64-apple-macosx14.0"
    #endif
    // 工具链里的 Testing.framework 最低 macOS 14；App 仍支持 macOS 13。
    testLinkSettings = [.unsafeFlags(["-target", testTarget])]

}
#endif

let package = Package(
    name: "LanesLite",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "StripCore", targets: ["StripCore"]),
        .executable(name: "LanesLite", targets: ["LanesLite"]),
    ],
    targets: [
        .target(name: "StripCore"),
        .executableTarget(
            name: "LanesLite",
            dependencies: ["StripCore"],
            linkerSettings: [
                .linkedFramework("AppKit", .when(platforms: [.macOS])),
                .linkedFramework("ApplicationServices", .when(platforms: [.macOS])),
                .linkedFramework("Carbon", .when(platforms: [.macOS])),
            ]
        ),
        .testTarget(name: "StripCoreTests", dependencies: ["StripCore"], swiftSettings: testSettings, linkerSettings: testLinkSettings),
    ]
)
