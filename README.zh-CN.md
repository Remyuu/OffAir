# OffAir

你自己看得见、屏幕共享里看不见的窗口。

OffAir 让一个窗口照常显示在你自己的屏幕上，同时不出现在会议软件和浏览器发给观众的画面里。把提词稿、后台数据或聊天窗口放进去，然后放心共享整个屏幕。

同一套代码提供三种用法：

- **Swift 库**：加进你自己的 Mac 应用。
- **应用**：自带一个笔记窗口和一个网页窗口。
- **命令行工具**：任何脚本、任何语言写的程序都能调用。

![笔记窗口：保护开启和关闭时的样子](docs/images/windows.png)

*笔记窗口在保护开启和关闭时的样子，由应用自己的视图渲染而成。*

[English](README.md)

## 它能做什么，不能做什么

OffAir 只依赖一个系统设置：`NSWindow.sharingType = .none`，并且向系统的窗口服务核实这个设置确实生效了。项目里其余的代码都是为了让这一个设置靠得住：能开能关，菜单和对话框也不进共享画面，文字不会跑到应用管不到的窗口里去。

以下是在一台 Apple 芯片 MacBook Pro、macOS 27.2.1 上共享整个屏幕时的实测结果：

| 采集画面的软件 | 录得到这个窗口吗 |
|---|---|
| Zoom 6.7.2，屏幕共享并本机录制 | 录不到 |
| Microsoft Teams，屏幕共享，用另一台设备观看 | 看不到 |
| Chrome 159、Safari 27.2 的 `getDisplayMedia` | 录不到 |
| 系统截图和录屏（⇧⌘5、`screencapture`） | 录不到 |
| ScreenCaptureKit 的视频流和截图，试过的所有配置 | 录不到 |
| `CGWindowListCreateImage`、`CGDisplayCreateImage` | 录不到 |
| **`CGDisplayStream`** | **录得到** |
| **`AVCaptureScreenInput`** | **录得到** |

所以它防不住所有录屏软件。

- **仍在使用那两条旧视频流接口的录屏软件，照样录得到这个窗口。** 普通应用没有办法在自己看得见的同时对它们隐藏。一款软件内部用哪条接口，从外面看不出来，所以正式使用前请先用你实际要用的软件试一次。
- **只测过这一个系统版本，而且苹果并不保证这个行为。** 有开发者在苹果开发者论坛上报告：在 macOS 15.4 及之后的系统上，带这个设置的窗口仍然被 ScreenCaptureKit 采集到了；苹果在那个帖子里的答复是，目前没有用来阻止屏幕采集的公开接口（[帖子 792152](https://developer.apple.com/forums/thread/792152)，另见 [859592](https://developer.apple.com/forums/thread/859592)）。测试机上没有出现这种情况。你的机器上可能会，系统更新也可能改变它。
- **对着屏幕拍的相机什么都拍得到。** 坐在你旁边的人也一样。
- **屏幕上有些东西不属于这个应用。** 中文、日文输入法的候选词窗口，把内容拖出窗口时跟着鼠标的图像，画中画视频，都是别的进程画的。直播时要往里放内容，请用粘贴，不要用输入法现打。
- **“已核实”的意思是系统接受了这个设置。** OffAir 观察不到录屏软件实际录到了什么。

测了什么、怎么测的、哪些没测，完整清单在 [docs/TESTED.md](docs/TESTED.md)（英文）。

## 在你的 Mac 上试一试

```bash
git clone https://github.com/Remyuu/OffAir.git
cd OffAir
scripts/make-app.sh
open build/OffAir.app
```

`scripts/make-app.sh --install` 会顺便把应用拷到 `/Applications`，并链接好 `offair` 命令。需要 macOS 13 或更新的系统，以及 Swift 工具链（Xcode 或命令行工具）。

然后自己验证一下：在笔记里打几个字，按 ⇧⌘5 给屏幕截一张图，图里没有这个笔记窗口。再用你平时开会或直播的软件做同样的事。

```bash
offair doctor
```

会报告你这个系统版本对这个设置的处理方式。

## 应用

- **笔记窗口**（⌘N）：富文本和图片，可以打字、粘贴、拖入。
- **网页窗口**（⇧⌘N）：任意网页，自带地址栏。
- 工具栏里的胶囊一眼说明状态：绿色表示窗口已隐藏并且系统核实了；橙色表示你关掉了保护；红色表示保护开着但没有生效。点它可以看详情和开关，也可以按 ⇧⌘H。
- ⇧⌘T 让窗口保持在最前。
- 窗口标题永远是“OffAir”。录屏软件能列出窗口标题，所以标题里不放你的内容。

应用有英文、简体中文和日文三种界面。

## 命令行

给脚本和其他语言的程序用：

```bash
# 把文字放进隐藏窗口。文字从标准输入进来。
pbpaste | offair show -

# 把一个命令不断输出的内容接在后面。
tail -f build.log | offair show --follow --read-only

# 一个文件或一个网页，指定位置并置顶。
offair show --file notes.rtf --frame 1000,80,480,360 --on-top
offair show --url localhost:3000/admin

# 用 JSON 报告核实过的状态，每行一条。
echo "launch codes" | offair show --json --fail-closed -
```

```json
{"event":"status","hidden":true,"level":"hidden","problems":[],"sharing_state":"none","window":26430}
{"event":"closed"}
```

核实到的状态每变一次，就多输出一行 `status`。`--fail-closed` 会在保护无法核实的期间把内容清空。命令行故意不提供“直接把文字写在参数里”的选项：参数对这台机器上的所有进程可见。全部选项见 `offair --help`。

## 库

添加依赖：

```swift
.package(url: "https://github.com/Remyuu/OffAir.git", from: "0.1.0")
```

**隐藏一个已有的窗口。** 在窗口显示之前调用一次。

```swift
import OffAir

window.hideFromScreenSharing()

// 窗口上屏之后：系统怎么说？
window.isHiddenFromScreenSharing     // 窗口服务核实后为 true
```

**可以开关的窗口。** 在现在的 macOS 上，同一个 `NSWindow` 隐藏第二次是不生效的（见 [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md)）。`OffAirWindow` 的做法是：每次改变设置，就把你的内容搬进一个新窗口，位置、工具栏和代理都不变。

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

**菜单和对话框也不进画面。** 右键菜单、保存面板、浮窗都是独立的窗口。

```swift
OffAirGuard.shared.start()                  // 从现在起，应用打开的每一个窗口
OffAirGuard.shared.exclude(mainWindow)      // 想让观众看到的窗口除外
```

**不外泄内容的文字视图和网页视图。** 系统自带的文字视图会把选中的文字写进右键菜单（“查询‘……’”），而菜单是另一个窗口。`OffAirTextView` 和 `OffAirWebView` 只提供普通的编辑命令，并关掉了会引用你内容的各种浮窗。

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

## 目录

| 路径 | 内容 |
|---|---|
| `Sources/OffAir` | 库。除 AppKit、WebKit、SwiftUI 之外没有依赖。 |
| `Sources/OffAirApp` | 应用和 `offair` 命令，建立在库之上。 |
| `Tests` | 直接向真实的窗口服务核对的测试，用 `scripts/test.sh` 运行。 |
| `scripts` | `make-app.sh` 打包应用，`make-icon.swift` 绘制图标。 |
| `docs` | 工作原理，以及实测记录。 |

测试用的窗口是全透明的，跑测试时屏幕上不会闪出任何东西。

## 许可

MIT，见 [LICENSE](LICENSE)。
