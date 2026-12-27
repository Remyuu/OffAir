# OffAir

你自己看得见、屏幕共享里看不见的窗口。

OffAir 把笔记、网页、AI 工作台、语音工具和用量面板放到同一套受保护的窗口中。每个窗口默认请求从屏幕共享中隐藏。实际效果取决于录屏软件采用的采集方式，详见下方的测试范围。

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

**[下载最新版本](https://github.com/Remyuu/OffAir/releases/latest)** 适用于 Apple 芯片和 macOS 13 或更高版本。下载名称以 `-arm64.zip` 结尾的压缩包，解压后把 OffAir.app 放入“应用程序”。0.8.0 以前的版本需要手动升级一次。发布包采用临时签名，未经 Apple 公证，macOS 可能会阻止首次打开。也可以按下方步骤从源码构建。

### 自动更新

从 0.8.0 起，标准版应用默认每天通过 Sparkle 向 GitHub 检查一次更新，在后台下载并验证签名，并在退出应用时安装。需要授权时会提示你。收起岛或关闭工作台不会退出应用。

打开岛上的 **更多 → 帮助**，可以立即检查更新、关闭自动检查，或只关闭“退出时自动安装更新”。有更新需要确认时，更多按钮会变成下载箭头。自动检查不会发送笔记、图像或模型密钥。更新清单和压缩包分别签名，详见[发布流程](docs/RELEASING.md)。

自定名称、图标或应用标识符的构建以及 Intel 构建只提供 GitHub 版本链接。`offair show`、`doctor` 和两个 Swift 库不启动更新服务。

### 从源码构建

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
- 点右上角的**四格按钮**，默认在岛内切换工具。蓝色对勾标出当前工具。需要更大空间时，选“主窗口”再点工具。岛和主窗口各自保留内容。
- **主窗口**里可以切换工具、插件商店、用量和 AI 设置。点左上角的返回箭头回到上一页。切换页面会保留笔记和任务队列，停止当前页面的采集和批处理，并重新开启保护。关闭主窗口会清除其中各页的临时内容。
- **图钉**让岛保持展开。点左边的状态标记查看保护开关和实际限制。每个新窗口都默认请求共享隐藏，手动关闭保护会让当前窗口进入共享画面。
- 在**插件商店**点卡片就能打开工具，点“管理”可停用工具或卸载模板。键盘在 OffAir 内时，⇧⌘P 打开商店，⌃⌘N 打开 AI 工作台，⌘, 打开 AI 设置，⇧⌘H 切换当前窗口的保护，⌘Q 退出。
- ⌘N、⇧⌘N 和 ⌥⌘N 分别切到主窗口里的笔记、网页和 AI 对话。需要并排查看两份内容时，在当前工具的 **⋯ › 窗口设置** 中选新建窗口。
- 在**没有刘海的屏幕**上，岛是顶部正中的一颗小胶囊。
- 所有窗口的标题都是应用的名字，不放你的内容：录屏软件能列出窗口标题。

![在岛内切换工具](docs/images/island-tools-zh.png)

![关掉保护时的岛，以及详情页](docs/images/island-states.png)

![普通笔记窗口在保护开启和关闭时的样子](docs/images/windows.png)

![AI 工作台的批量答题界面](docs/images/workbench-zh.png)

*示例由应用视图和模拟回答生成。*

收起的岛比刘海每侧宽 36 点，并且盖在菜单栏上面。如果当前应用的菜单多到一直排到刘海旁边，最靠近刘海的那一项会被它盖住一截。**⋯ › 灵动岛设置 › 在摄像头两侧显示状态** 可以把两侧关掉：收起的岛就不比刘海宽，要用时把鼠标指向刘海即可。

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
.package(url: "https://github.com/Remyuu/OffAir.git", from: "0.8.0")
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

插件商店可以启停内置工具、安装问卷整理、会议纪要和邮件回复模板，也能导入本地 JSON 模板。[示例模板](docs/plugins/checklist.json) 可以直接导入。商店不下载或执行第三方代码。原生工具通过 OffAirKit 的 OffAirTool 协议接入。

```swift
@MainActor
final class CountdownTool: OffAirTool {
    static let manifest = ToolManifest(id: "countdown", name: ["en": "Countdown", "zh-Hans": "倒计时"], symbol: "timer")
    init(context: ToolContext) {}
    func makeView() -> NSView { NSTextField(labelWithString: "25:00") }
}

try ToolRegistry.shared.register(CountdownTool.self)
```

[插件说明](docs/PLUGINS.md) · [工具接口](docs/TOOLS.md) · [模型服务](docs/AI.md)

## AI 工作台

1. 当前仅支持 OpenAI 的 GPT。打开 **AI 设置**（⌘,），粘贴 OpenAI API 密钥，按回车存入登录钥匙串。所有 AI 工具共用一个模型，提供 15 款可选，默认 GPT-6.3 Astra。点「检查密钥和模型」可查看账户列出的型号，未列出的会变灰，应用不会自动切换。
2. 选择直接答案、分步讲解、翻译、摘要与待办、提取文字、润色改写或自定义任务。工作台内按 ⇧⌘1 框选屏幕区域，⇧⌘V 粘贴，⌘O 批量导入。全局选区快捷键可在岛上的“⋯ › 灵动岛设置”中开启，默认关闭。截图需要 macOS 14 及以上和录屏许可，Esc 取消。
3. 答题时短题每行一题，多行题用空行分隔，编号题保留选项。其他任务保留整段文本。每个图片文件或 PDF 页面各占一行。可多选 2–4 张待处理图片，点「多图合并」一起提交。队列最多 500 项，输入合计最多 160 MiB。
4. 填写共用要求，点击开始。默认先预览，勾选自动处理后下一次导入成功的内容会直接发送。可停止、继续、逐项重做、重试失败项、复制或导出 CSV。窗口关闭后清除内存中的内容。岛上使用精简界面，点调节按钮展开备注和自动处理。
5. AI 直接处理提供的内容。没有连接外部题库，没有自动操作第三方表单。模型回答可能有误。

## 语音与用量

[插件商店](docs/images/store-zh.png) · [灵动岛](docs/images/workbench-island-zh.png) · [语音翻译](docs/images/voice-zh.png) · [用量面板](docs/images/usage-zh.png)

这些界面图使用测试输入和模拟模型响应。用量面板中的数值来自合成数据。


- 实时语音翻译和面试问答可选择麦克风或系统声音。选择源语言和目标语言，点击开始。需要本机语音识别资源和相应的系统授权。停顿后按段发送转写文本。面试问答可附加岗位和个人经历，也支持键入问题。点击停止、关闭窗口或切换岛上工具会停止采集。
- 用量面板只统计本机 OffAir 发出的模型请求，按天和模型保存汇总。服务没有返回的数据无法推算。点击齿轮给用过的模型填写每百万 Token 的美元单价。费用按当前单价估算，不能替代账单。
- 屏幕隐藏不会阻止模型服务收到你发送的文字、选区、图片、语音转写或备注。调用可能产生费用。第三方模型服务、外部共享软件与真实音视频硬件需要单独验证。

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
