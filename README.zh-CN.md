# OffAir

你自己看得见、屏幕共享里看不见的窗口。

OffAir 让一个窗口照常显示在你自己的屏幕上，同时不出现在会议软件和浏览器发给观众的画面里。把提词稿、后台数据或聊天窗口放进去，然后放心共享整个屏幕。

同一套代码提供三种用法：

- **Swift 库**：加进你自己的 Mac 应用。
- **应用**：贴在屏幕顶部的摄像头“刘海”两侧，像一座“灵动岛”，鼠标指过去就展开。
- **命令行工具**：任何脚本、任何语言写的程序都能调用。

![岛收起和展开时的样子](docs/images/island.png)

*岛收起和展开时的样子，由应用自己的视图渲染而成。在 MacBook 上，收起的岛中间那一段就是刘海所在的位置。*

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

表里的各条采集接口也对“岛”实测过：展开时、收起时、展开和收起的过程中。各款软件是用带同一设置的普通窗口测的。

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

OffAir 不进程序坞，也不往菜单栏里加任何东西。请看屏幕顶部：岛会先展开做一次自我介绍，然后收回到刘海两侧。

然后自己验证一下：把鼠标移到岛上，点一下图钉让它保持展开，点进去打几个字，再给整个屏幕截一张图（⇧⌘3），图里没有这座岛。再用你平时开会或直播的软件做同样的事。

```bash
offair doctor
```

会报告你这个系统版本对这个设置的处理方式。

## 应用

OffAir 是屏幕顶部的一座“岛”。它不进程序坞，也没有自己的菜单栏，所以屏幕左上角显示的始终是你正在用的那个应用。

- **收起时**，它就是稍微加宽了一点的刘海。左边的小图标是状态：绿色表示岛已隐藏并且系统核实了；橙色表示你关掉了保护；红色表示保护开着但没有生效。
- **鼠标指过去**就展开，移开就收起。展开不碰键盘：你打的字仍然进你正在用的应用。
- **点进文字里**才在岛里输入。之后键盘一直留在岛里，直到你点别处或按 Esc；这期间它也不会变成当前应用。
- 岛里有**一份笔记**（富文本和图片，可以打字、粘贴、拖入）、**一个网页**（自带地址栏）和**一个 AI 对话**，用四个方块图标的按钮在它们之间选择。
- **图钉**让它保持展开。左边的胶囊打开详情和保护开关。**⋯** 里是其余的功能：三种大小、保存笔记、AI 设置、笔记、网页和对话的普通窗口（同样不进共享）、讲题助手窗口（观众也看得到），以及退出。
- 键盘在岛里时：⇧⌘H 开关保护，⇧⌘T 保持展开，⌘S 保存笔记，⌘N、⇧⌘N、⌥⌘N 和 ⌃⌘N 打开笔记、网页、AI 对话或讲题助手窗口，⌘, 打开 AI 设置，⌘Q 退出。
- 在**没有刘海的屏幕**上，岛是顶部正中的一颗小胶囊。
- 所有窗口的标题都是应用的名字，不放你的内容：录屏软件能列出窗口标题。

![关掉保护时的岛，以及详情页](docs/images/island-states.png)

![普通笔记窗口在保护开启和关闭时的样子](docs/images/windows.png)

![讲题助手在选图前后和直接答案的样子](docs/images/solve.png)

*关掉保护时的岛和它的详情页，普通笔记窗口在保护开启和关闭时的样子，以及讲题助手在选图前后和直接答案的样子。这里的图都由应用自己的视图渲染而成。*

收起的岛比刘海每侧宽 36 点，并且盖在菜单栏上面。如果当前应用的菜单多到一直排到刘海旁边，最靠近刘海的那一项会被它盖住一截。**⋯ › 在摄像头两侧显示状态** 可以把两侧关掉：收起的岛就不比刘海宽，要用时把鼠标指向刘海即可。

应用有英文、简体中文和日文三种界面。

## 名称与图标

OffAir 不进程序坞，也没有菜单栏，但它是一个普通进程。和所有正在运行的程序一样，它会出现在“活动监视器”里，显示的是它的程序包的名字和图标。

这两样在打包时由你决定：

```bash
OFFAIR_APP_NAME="Scratchpad" OFFAIR_ICON=~/scratchpad.icns scripts/make-app.sh --install
```

| 变量 | 决定什么 | 默认值 |
|---|---|---|
| `OFFAIR_APP_NAME` | 应用、程序包和可执行文件的名字。活动监视器、访达和 `ps` 显示的是它，应用自己的菜单、“关于”面板和窗口标题也是它。 | `OffAir` |
| `OFFAIR_ICON` | 图标，一个 `.icns` 文件。 | 本项目的图标 |
| `OFFAIR_BUNDLE_ID` | 程序包标识符。应用的设置存在它名下。 | `io.github.remyuu.offair` |
| `OFFAIR_COMMAND` | `--install` 链接的命令名。 | `offair` |

**名字和图标必须是你自己的。** 不能用 macOS 系统进程的，也不能用别家公司软件的。借来的名字只有一个用处，就是误导查看进程列表的人，OffAir 不做这件事。脚本认得出来的情况会直接拒绝：

- 这台 Mac 上已有应用的名字、可执行文件名或标识符；
- macOS 系统进程或系统命令的名字，以及以 `com.apple` 开头的标识符；
- [`scripts/reserved-names.txt`](scripts/reserved-names.txt) 里列出的常用软件的名字；
- 放在别的应用里面或系统文件夹里的图标文件。

脚本认不全，认不出来的情况同样适用这条规则。

**进程不隐藏，改了名的应用仍然说明自己是什么。** 它和别的程序一样留在活动监视器和 `ps` 里，OffAir 不会去改变这一点。它的“关于”面板和 `doctor` 命令都写明基于 OffAir，`Info.plist` 里带有 `OffAirVersion` 这一项。

`--install` 只替换这个脚本以前装上去的应用和命令。通过命令启动应用时，`ps` 里还会显示这个命令的路径。

如果你是把这个库加进自己的应用，以上都不适用：进程本来就以你的应用的名字和图标运行。

## 命令行

给脚本和其他语言的程序用：

```bash
# 把文字放进隐藏窗口。文字从标准输入进来。
pbpaste | offair show -

# 把一个命令不断输出的内容接在后面。
tail -f build.log | offair show --follow --read-only

# 一个文件或一个网页，放进窗口，指定位置并置顶。
offair show --file notes.rtf --frame 1000,80,480,360 --on-top
offair show --url localhost:3000/admin

# 不用窗口，放进岛里，并保持展开。
pbpaste | offair show --island --on-top -

# 用 JSON 报告核实过的状态，每行一条。
echo "launch codes" | offair show --json --fail-closed -
```

```json
{"event":"status","hidden":true,"level":"hidden","problems":[],"sharing_state":"none","window":26430}
{"event":"closed"}
```

核实到的状态每变一次，就多输出一行 `status`。`--fail-closed` 会在保护无法核实的期间把内容清空。命令行故意不提供“直接把文字写在参数里”的选项：参数对这台机器上的所有进程可见。全部选项见 `offair --help`。

`offair show` 用岛显示内容时，不会从当前应用手里拿走键盘。想看看你自己的录屏软件在岛展开、收起的瞬间表现如何，可以让它定时开合：`offair show --island --cycle 0.5 -`。

## 库

添加依赖：

```swift
.package(url: "https://github.com/Remyuu/OffAir.git", from: "0.6.0")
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

它同样能承载面板和你自己的窗口类，“岛”就是这样做出来的：

```swift
let panel = OffAirWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], windowClass: NSPanel.self)
panel.window.level = .statusBar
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

## 工具

笔记、网页、AI 对话和讲题助手都是“工具”：遵循 `OffAirTool` 的类，这个协议在本包的 `OffAirKit` 库里。工具把一个视图交给岛或窗口，在清单里写明自己需要什么，并且只在处于前台时工作。登记了哪些工具，岛里就有哪些。

```swift
@MainActor
final class CountdownTool: OffAirTool {
    static let manifest = ToolManifest(id: "countdown", name: ["en": "Countdown", "zh-Hans": "倒计时"], symbol: "timer")
    init(context: ToolContext) {}
    func makeView() -> NSView { NSTextField(labelWithString: "25:00") }
}

try ToolRegistry.shared.register(CountdownTool.self)
```

接口和规则见 [docs/TOOLS.md](docs/TOOLS.md)。这套接口是新的，1.0 之前还会变。有一条规则值得先知道：既采集屏幕、系统声音或摄像头，又让模型就这些内容自由作答的工具，不能隐藏。它只能用一个正在看你屏幕的人也看得到的窗口。

## 模型

“AI 对话”向模型提问，把回答写在岛里或窗口里，观众看不到。它只回答你输入的内容，不看你的屏幕，不听声音，也不用摄像头。

**讲题助手**（⌃⌘N）接收一张题目照片：可以把图片拖进来或粘贴，也可以选择文件，或用摄像头拍一张。它把图片发给你选的服务，并把回答一边生成一边写出来。**直接答案**先给最终答案；**分步讲解**给出步骤。图片和回答只在内存里。和对话不同，它的窗口正在看你屏幕的人也看得到，也不能隐藏，因为它采集图片并让模型作答。只有你按“摄像头”时才会打开摄像头，第一次系统会问你要权限。

- 两个工具都可以用 **Claude API** 或 **OpenAI API**，密钥用你自己的，在 **⋯ › AI 设置…** 里填。密钥存在你的登录钥匙串里；填密钥的那个窗口同样不进屏幕共享。
- 你在对话里输入的内容，或讲题助手发送的图片和备注，从这台 Mac 直接发给你选的那家服务。OffAir 没有服务器，没有账号，也不收集任何数据。发出第一个问题之前，工具会先写明问题将发到哪里。
- 对话、图片和回答只在内存里，关掉窗口或退出就没有了。
- 请求是照两家服务的文档写的，还没有向任何一家真正发过请求。在你用自己的密钥试过之前，请把两个工具都当作未经实测的功能。

你自己写的工具通过 `context.ai` 用同样的模型。发送了什么、密钥存在哪里、怎样接入别的服务，见 [docs/AI.md](docs/AI.md)。

## 目录

| 路径 | 内容 |
|---|---|
| `Sources/OffAir` | 库。除 AppKit、WebKit、SwiftUI 之外没有依赖。 |
| `Sources/OffAirKit` | 工具是什么：协议、清单、登记表。`AI` 里是通向模型的那部分。 |
| `Sources/OffAirApp` | 应用和 `offair` 命令，建立在两者之上。自带的工具在 `Tools` 里。 |
| `Tests` | 直接向真实的窗口服务核对的测试，用 `scripts/test.sh` 运行。 |
| `scripts` | `make-app.sh` 打包应用，`make-icon.swift` 绘制图标。 |
| `docs` | 工作原理、实测记录、怎样写一个工具，以及怎样接入模型。 |

测试用的窗口是全透明的，跑测试时屏幕上不会闪出任何东西。有三个测试会影响到测试之外，默认不跑，需要时自己打开。`OFFAIR_KEYBOARD_TEST=1` 加上那个像“点进岛里”一样短暂接管键盘的测试：它运行时请不要碰键盘，这时按下的键会进到测试里，还可能让整轮测试提前结束。`OFFAIR_POINTER_TEST=1` 加上用真实鼠标位置的那个测试，它会在屏幕上显示一座岛。`OFFAIR_KEYCHAIN_TEST=1` 加上使用真实登录钥匙串的那个测试：它会写入一条自己的临时条目，读回、修改再删掉；钥匙串锁着时会要密码。摄像头测试用的是替身摄像头，不会打开真实摄像头。

## 许可

MIT，见 [LICENSE](LICENSE)。
