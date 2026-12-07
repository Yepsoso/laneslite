# LanesLite（M1）

macOS 滚动平铺窗口管理器的最小原型：**开窗 → 自动进条 → 快捷键/触控板切窗并滚动视口**。
思路参考 PaperWM / niri / LanesMac 的公开资料，代码为独立实现。

## 解决什么问题

开了几个窗口就开始互相挡，写东西时来回找网页和笔记很费劲。LanesLite 可以让资料和编辑器左右并排，也能用键盘切换一整排窗口。

## 使用截图

![LanesLite 左右双窗的使用演示](docs/screenshots/usage.png)

图中是两个示例窗口，按 LanesLite 的双窗规则左右平铺。

## 下载

到 [Releases](https://github.com/Yepsoso/laneslite/releases) 下载 `LanesLite-*-macOS-AppleSilicon.zip`，解压打开 App，再给它开启辅助功能权限（系统设置 › 隐私与安全性 › 辅助功能）。

当前版本 v0.0.2，改了什么看 [更新记录](CHANGELOG.md)。

## 双窗平铺

菜单「窗口模式 ▸ 平铺」是横向滚动条带：切窗口时焦点列会滚到屏幕中间（包括首尾，两侧可以留白）。

双窗是另外一种用法，不会自动取代滚动平铺。从菜单栏 **选择平铺窗口 → 左侧窗口 / 右侧窗口** 分别点选窗口后，才进入双窗；同一应用的不同窗口也可以分别选。要退出时，选「退出双窗，回到滚动平铺」，或再点一次「窗口模式 ▸ 平铺」。

进入双窗后，通过 Dock、⌘Tab 或点击其他窗口切换时，有空位就先填入空位；左右两侧都有窗口时，新窗口才替换刚才选中的一侧，另一侧位置和大小保持不变。空位以窗口实际位置为准：只有仍贴合该侧平铺尺寸和位置的窗口才占位，旧窗口的局部覆盖不算占位；隐藏、最小化或移走的窗口释放槽位。被替换的窗口不最小化、不隐藏，保留在原位置后方。双窗模式不再横向滚动；左右焦点快捷键仅切换这两个槽位。窗口关闭后该侧留空，可重新从菜单选择。

左右两侧各记各的宽度档位，比例相对所在屏幕的可用宽度：

| 档位 | 宽度 | 说明 |
|---|---|---|
| 窄 | 1/3 屏宽 | 混合模式默认，中间留出居中浮层的位置 |
| 中 | 1/2 屏宽 | 默认档 |
| 宽 | 2/3 屏宽 | |

左窗贴所在屏的左边，右窗贴右边，两侧宽度互不影响；两侧在同一块屏上而加起来放不下时，按比例缩到刚好放得下。
菜单「双窗宽度 ▸ 左窗宽度 / 右窗宽度」可以直接点选档位，**⌃⌥V** 在窄 → 中 → 宽之间循环当前该调的那一侧（混合模式下看焦点窗口的规则，其余时候看当前选中的槽）。

双窗之外不留任何遮挡：手动双窗时，其余窗口停靠到屏外（只露一条缝）；混合模式时它们浮在屏幕正中，盖在双窗上面。

## 结构

```
LanesLite/
├── Package.swift
├── Sources/
│   ├── StripCore/              # 纯逻辑，跨平台（Linux 可编可测）
│   │   ├── Geometry.swift      #   Rect、WindowID
│   │   ├── StripConfig.swift   #   间距/预设宽度/居中模式/屏外停靠
│   │   ├── CenteredWidth.swift #   宽度三档：窄/中/宽（居中比例 + 双窗比例）
│   │   ├── WindowModes.swift   #   模式、每个 App 的规则、居中宽度、双窗宽度（UserDefaults）
│   │   ├── TilePair.swift      #   双窗：左右两槽、各自宽度、占位核对
│   │   ├── DisplayStrips.swift #   每屏一条带 + 一层居中浮层；三种摆放模式
│   │   ├── WindowActivity.swift #  最小化 / 隐藏的「停用」判定
│   │   ├── MixedSnap.swift      #   混合模式：拖完的窗口落到哪个预设（落点 + 宽度档）
│   │   ├── Strip.swift         #   条带模型：插入、删除、焦点、滚动、吸附、换列、改宽
│   │   └── Layout.swift        #   视口偏移 → 每个窗口的屏幕 frame（含屏外停靠）
│   └── LanesLite/              # macOS App（全部 #if os(macOS)；Linux 上只打印提示）
│       ├── main.swift          #   NSApplication 入口（.accessory 菜单栏 App）
│       ├── AppDelegate.swift   #   权限 → 冲突体检 → 启动控制器；退出时还原窗口
│       ├── AccessibilityPermission.swift  # AXIsProcessTrustedWithOptions + 打开设置 + 轮询
│       ├── AXWindow.swift      #   AXUIElement 封装：读写位置尺寸、聚焦、过滤对话框
│       ├── WindowTracker.swift #   AXObserver + NSWorkspace：新窗口/关窗/最小化/焦点/App 退出
│       ├── StripController.swift # 事件 → Strip → layout → AX 写回；简单滚动动画
│       ├── HotKeys.swift       #   Carbon RegisterEventHotKey + 默认键位
│       ├── ScrollGestureTap.swift # CGEventTap：⌃⌥ + 两指横扫/滚轮 → 滚条带
│       ├── ConflictChecker.swift  # 台前调度 / 其他窗口管理器检测
│       ├── MenuBarController.swift # 菜单栏 “▥ 3/8”
│       └── ScreenGeometry.swift   # NSScreen ↔ AX 坐标换算
├── Tests/StripCoreTests/   # 条带、双窗、混合模式、宽度、会话测试
├── Resources/Info.plist        # LSUIElement 菜单栏 App
└── Scripts/build-app.sh        # Mac 上打包 .app + 签名
```

## 跑单测（Swift 6+，Swift Testing）

```bash
swift test          # 只依赖 StripCore，Linux 上即可通过
```

## 在 Mac 上构建运行（App 支持 macOS 13+；本机单测需要 macOS 14+、Swift 6+）

```bash
cd LanesLite
swift build                     # 1. 先确认 AppKit 部分能编过
swift test                      # 2. 单测
./Scripts/build-app.sh          # 3. 打包成 build/LanesLite.app（ad-hoc 签名）
open build/LanesLite.app        # 4. 运行：会弹辅助功能授权，去系统设置打开 LanesLite
```

注意：
- 直接 `swift run` 也能跑，但辅助功能权限会记在“终端/iTerm”名下，建议用 .app。
- ad-hoc 签名每次重编，系统会把它当新 App，需要在“辅助功能”里删掉旧条目重新勾选。
  想省事：钥匙串访问 → 证书助理 → 创建证书（代码签名，自签），名字如 `LanesLite Dev`，
  然后 `SIGN_IDENTITY="LanesLite Dev" ./Scripts/build-app.sh`。
- 先关掉台前调度、Rectangle/Magnet/AeroSpace/yabai/Amethyst 等。

## 默认快捷键

| 动作 | 快捷键 |
|---|---|
| 焦点左 / 右 | ⌃⌥← / ⌃⌥→（或 ⌃⌥H / ⌃⌥L） |
| 第一个 / 最后一个 | ⌃⌥⌘← / ⌃⌥⌘→ |
| 窗口左移 / 右移 | ⌃⌥⇧← / ⌃⌥⇧→（或 ⌃⌥⇧H / L） |
| 窗口移到上一屏 / 下一屏 | ⌃⌥⇧↑ / ⌃⌥⇧↓ |
| 循环宽度 1/3 → 1/2 → 2/3 | ⌃⌥R |
| 循环当前 App 的居中宽度（窄 → 中 → 宽） | ⌃⌥W |
| 循环双窗宽度（窄 → 中 → 宽） | ⌃⌥V |
| 切混合模式 / 回到平铺 | ⌃⌥M |
| 当前 App 总是居中 / 取消 | ⌃⌥C |
| 焦点列居中 | ⌃⌥⇧C |
| 浮动 / 回到条带 | ⌃⌥T |
| 暂停 / 继续 | ⌃⌥Q |
| 滚动条带 | 按住 ⌃⌥ + 两指左右扫（或滚轮） |

## 居中 / 平铺 / 混合三种模式

菜单栏图标里有「窗口模式 ▸ 居中 / 平铺 / 混合」三选一，选完立刻重排；
居中窗口在你切到它时按当前设置调整，后台窗口保持原位。
选择存在 `UserDefaults`（`layoutMode`）里，重启后保留。

- **居中（默认）**：你切到哪个窗口，就把它放在所在屏幕正中，宽约为可用屏宽的 3/4、高度铺满可用区。
  开第二个窗口时直接盖在第一个上面，不进平铺条带。
- **平铺**：窗口进入横向滚动条带；某屏只剩一个窗口时它自动居中（宽 3/4），
  开第二个就回到平铺，关到只剩一个又回到居中。
- **混合**：双窗层和居中浮层并存。指定的 App 固定占双窗的左槽或右槽，
  其余窗口（没指定规则的一律算）全部居中浮在最上层，浮在双窗上面。

**⌃⌥M** 在混合和平铺之间来回切。

### 混合模式怎么用

1. 菜单「窗口模式 ▸ 混合」切到混合模式。
2. **直接拖就行**：混合模式下窗口可以自己拖位置、拖大小，不用一趟趟去菜单里挑。
   松手时 LanesLite 把窗口落到最接近的那个预设上，并把这个 App 的规则和宽度记下来：
   - 贴到屏幕左边 → 双窗左；贴到右边 → 双窗右；停在中间 → 居中浮层。
   - 宽度落到最接近的那一档：双窗是窄 1/3、中 1/2、宽 2/3 屏宽，
     居中是窄 1/2、中 3/4、宽 9/10 屏宽（见下面两张表）。
   - 拖的时候 LanesLite 不跟手抢位置，松手才动。
   - 只是点了一下没拖，窗口按原样重排一次。
3. 菜单「窗口规则 ▸」里给某个 App 选「双窗左」或「双窗右」，它就固定占那一侧。
   同一个 App 的多个窗口时，最近获得焦点的那个占位，其余的回到居中浮层。
4. 没指定规则的 App 全部居中——不需要逐个设置。

居中浮层是常驻的一层：里面的窗口都会摆到屏幕正中，不等焦点，切换窗口也不会掉位置。
混合模式下没设过宽度的 App 用「窄」档（1/2 屏宽），中间那条缝留给居中浮层。

### 窗口规则（按 App）

菜单「窗口规则 ▸」可以给每个 App 定一条规则：

| 规则 | 作用 |
|---|---|
| 跟随全局模式 | 清掉这条规则，跟着当前模式走 |
| 平铺 | 在平铺模式下进条带，不居中 |
| 居中 | 在平铺模式下也居中，不进条带（⌃⌥C 标记的就是这一条） |
| 双窗左 | 混合模式下固定占左槽 |
| 双窗右 | 混合模式下固定占右槽 |

规则按 bundleID 存在 `UserDefaults`（`windowRulesByBundleID`）里，重启后保留。
老版本存的「总是居中的 App」名单（`alwaysCenteredBundleIDs`）会在第一次读入时自动迁移成居中规则。

最小化（⌘M）和隐藏（⌘H）的窗口会「停用」：不参与布局、不写位置、不抬、不激活——
写位置会把它们叫回屏幕。重排前还会实地查一遍（有的 App 不发 AX 通知），
所以最小化 / 隐藏的窗口不会自己弹回来。恢复之后放回原来的屏，列宽沿用停用前那一档。

## 居中宽度的三档（每个 App 各记各的）

居中窗口的宽度分三档，比例相对可用屏宽，高度一律铺满可用区：

| 档位 | 宽度 | 说明 |
|---|---|---|
| 窄 | 1/2 屏宽 | |
| 中 | 3/4 屏宽 | 默认档 |
| 宽 | 9/10 屏宽 | |

比例是配置常量（`StripConfig.centeredWidthRatioNarrow / Medium / Wide`）。
每个 App（按 bundleID）记住自己用哪一档，存在 `UserDefaults`
（`centeredWidthsByBundleID`）里，重启后保留；没设置过的 App 用默认的「中」。

- **⌃⌥W**：在窄 → 中 → 宽之间循环当前窗口所属 App 的档位，切完立刻按新宽度重新居中。
  菜单栏「当前 App 居中宽度 ▸」里能直接点选窄/中/宽，也能看到当前是哪一档。
- 居中模式、平铺模式下的单窗口居中、⌃⌥C 标记的「总是居中」的 App，三种情况
  都按这个窗口所属 App 自己的档位来。
- 混合模式例外：没设过宽度的 App 用「窄」档，中间那条缝要留给居中浮层，
  用默认的「中」会把两侧的双窗整个盖住。

## 多屏和会话恢复

每块显示器各有一条条带，保留各自的列顺序、焦点和滚动位置。上一屏/下一屏按屏幕从左到右、横坐标相同时从上到下排序，到两端停止。拔屏后把窗口按原顺序追加到最近屏；重新接入的屏从空条带开始。

屏外窗口优先停靠到没有邻屏的一侧；左右均有屏时可停到底边。四周都有屏时选择占用邻屏面积最小的位置。AX 无法真正隐藏或裁剪窗口，实际露边和系统强制夹回行为仍需 GUI 验证。

布局变化后约 0.4 秒保存到 `~/Library/Application Support/LanesLite/session.json`，正常退出前再保存一次。下次启动时，对当时已经存在的窗口，按 App bundleID 和完整标题恢复屏幕、顺序和列宽。不自动启动 App 或打开文档。标题变了就按新窗口处理；同一 App 的同标题窗口按扫描顺序一对一匹配，无法保证区分它们。没有 bundleID 或读不到标题的窗口参与布局，但不写入会话。

如果构建环境只允许项目内写入，使用下面的命令（仅调整本次构建缓存，不修改系统设置）：

```bash
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
swift build --disable-sandbox --cache-path .build/cache --config-path .build/config --security-path .build/security
swift test --disable-sandbox --cache-path .build/cache --config-path .build/config --security-path .build/security
./Scripts/build-app.sh
```

## 想帮忙改进

发现问题可以发 Issue。想提交代码改动，请开 Pull Request（合并请求）。由仓库维护者 Yepsoso 审核后再决定是否合并。
