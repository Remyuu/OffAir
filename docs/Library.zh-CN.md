# Swift 库与自定义构建

在 Swift Package Manager 中添加包依赖。使用窗口保护时，在目标中链接 `OffAir`，开发工具时再链接 `OffAirKit`。

```swift
.package(url: "https://github.com/Remyuu/OffAir.git", from: "0.9.0")
```

**为已有窗口请求保护。** 在窗口显示之前调用一次。

```swift
import OffAir

window.hideFromScreenSharing()

// 窗口上屏之后：系统怎么说？
window.isHiddenFromScreenSharing     // 窗口服务核实后为 true
```

**可以开关的窗口。** 部分系统上，重复切换同一个 `NSWindow` 的隐藏状态可能失败（见 [docs/HOW-IT-WORKS.md](HOW-IT-WORKS.md)）。`OffAirWindow`  在每次切换保护时会把内容移到新窗口，位置、工具栏和代理都不变。

```swift
let pane = OffAirWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320))
pane.window.title = "Notes"
pane.contentView = myView
pane.onStatusChange = { status in
    switch status.level {
    case .hidden:  break                    // 已开启，窗口服务已核实
    case .visible: break                    // 已关闭
    case .failing: print(status.problems)   // 开着，但没有生效
    }
}
pane.show()

pane.isProtected = false    // 观众现在看得到
pane.isProtected = true     // 再次隐藏，并再次核实
```

它也可以承载面板和自定义窗口类，灵动岛就使用了这种方式。

```swift
let panel = OffAirWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], windowClass: NSPanel.self)
panel.window.level = .statusBar
```

**为菜单和对话框请求保护。** 右键菜单、保存面板、浮窗都是独立的窗口。

```swift
OffAirGuard.shared.start()                  // 从现在起，应用打开的每一个窗口
OffAirGuard.shared.exclude(mainWindow)      // 想让观众看到的窗口除外
```

**减少文字和网页预览。** 系统自带的文字视图会把选中的文字写进右键菜单（“查询‘……’”），而菜单是另一个窗口。`OffAirTextView` 和 `OffAirWebView` 只提供普通的编辑命令，并关掉了会引用你内容的各种浮窗。

```swift
let (scrollView, textView) = OffAirTextView.makeScrollable()
let webView = OffAirWebView(frame: .zero, configuration: WKWebViewConfiguration())
```

**SwiftUI。**

```swift
WindowGroup {
    SecretsView()
        .hiddenFromScreenSharing()
}
```

### 开发原生工具

原生工具通过 `OffAirKit` 的 `OffAirTool` 协议接入。在 [BuiltInTools.swift](../Sources/OffAirApp/Tools/BuiltInTools.swift) 中登记工具类型，然后重新构建。下面是一个显示固定时间的最小示例。

```swift
@MainActor
final class CountdownTool: OffAirTool {
    static let manifest = ToolManifest(id: "countdown", name: ["en": "Countdown", "zh-Hans": "倒计时"], symbol: "timer")
    init(context: ToolContext) {}
    func makeView() -> NSView { NSTextField(labelWithString: "25:00") }
}

try ToolRegistry.shared.register(CountdownTool.self)
```

[插件说明](PLUGINS.md) · [工具接口](TOOLS.md) · [模型服务](AI.md)

## 名称与图标

打包时可以指定自己的应用名称和图标。

```bash
OFFAIR_APP_NAME="Scratchpad" OFFAIR_ICON=~/scratchpad.icns scripts/make-app.sh --install
```

| 变量 | 决定什么 | 默认值 |
|---|---|---|
| `OFFAIR_APP_NAME` | 应用、程序包和可执行文件的名字。活动监视器、访达和 `ps` 显示的是它，应用自己的菜单、“关于”面板和窗口标题也是它。 | `OffAir` |
| `OFFAIR_ICON` | 图标，一个 `.icns` 文件。 | 本项目的图标 |
| `OFFAIR_BUNDLE_ID` | 程序包标识符。应用的设置存在它名下。 | `io.github.remyuu.offair` |
| `OFFAIR_COMMAND` | `--install` 链接的命令名。 | `offair` |

请使用自己的名称和图标。打包脚本会检查已安装的应用、系统进程、[保留名称](../scripts/reserved-names.txt)与图标来源。改名后的应用仍会出现在活动监视器和 `ps` 中。“关于”、`doctor` 和程序包内的 `OffAirVersion` 都会标明来源。使用 Swift 库的应用保留自己的身份。

## 目录

| 路径 | 内容 |
|---|---|
| `Sources/OffAir` | 库。除 AppKit、WebKit、SwiftUI 之外没有依赖。 |
| `Sources/OffAirKit` | 工具协议、清单、注册表和模型服务。 |
| `Sources/OffAirApp` | 应用和 `offair` 命令，建立在两者之上。自带的工具在 `Tools` 里。 |
| `Tests` | 直接向真实的窗口服务核对的测试，用 `scripts/test.sh` 运行。 |
| `scripts` | `make-app.sh` 打包应用，`make-icon.swift` 绘制图标，`package-release.sh` 生成签名发布包。 |
| `docs` | 工作原理、实测记录、怎样写一个工具，以及怎样接入模型。 |
