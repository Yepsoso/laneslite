# LanesLite

LanesLite 帮你在 Mac 上摆好几个窗口。比如你想左边看网页、右边写东西，可以让它把两个窗口分到左右两边。你也可以把一排窗口横着排开，再用键盘来回切。

## 解决什么问题

开了几个窗口就开始互相挡，写东西时来回找网页和笔记很费劲。LanesLite 可以让资料和编辑器左右并排，也能用键盘切换一整排窗口。

## 使用截图

![LanesLite 左右双窗的使用演示](docs/screenshots/usage.png)

图中是两个示例窗口，按 LanesLite 的双窗规则左右平铺。

## 怎么用

1. 从 [下载页](https://github.com/Yepsoso/laneslite/releases/latest) 下载 ZIP，解压后双击 **LanesLite.app**。
2. 打开「系统设置 → 隐私与安全 → 辅助功能」，打开 **LanesLite** 的权限。它靠这个权限移动窗口。
3. 点菜单栏里的 LanesLite 图标，进「窗口模式 → 平铺」。按 **Control + Option + 左箭头或右箭头**，就能切换窗口。
4. 想固定两边的窗口，点「选择平铺窗口」，再各选一个「左侧窗口」和「右侧窗口」。

App 支持 macOS 13 或更高版本。下载页会标明安装包适用的芯片。安装包使用临时签名，也可以在自己的 Mac 上构建。

## 自己构建

装好带 Swift 6 的 Xcode 或命令行工具，在项目文件夹打开终端：

    bash Scripts/build-app.sh
    open build/LanesLite.app

## 版本记录

- 0.0.1 首次公开。可以滚动平铺，也可以手动选两个窗口放到左右两边。

## 想帮忙改进

发现问题可以发 Issue。想提交代码改动，请开 Pull Request（合并请求）。由仓库维护者 Yepsoso 审核后再决定是否合并。
