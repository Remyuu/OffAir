# OffAir

[English](README.md) · **[下载 Mac 版](https://github.com/Remyuu/OffAir/releases/latest)** · [0.8.0 更新说明](https://github.com/Remyuu/OffAir/releases/tag/0.8.0)

在 Mac 屏幕顶部放一份讲稿、一个网页或实时翻译。鼠标移到灵动岛就能查看，处理多张图片或整份 PDF 时可以切到主窗口。使用笔记和网页无需配置 AI 密钥。

OffAir 默认请求 macOS 在共享屏幕时隐藏它的窗口。**部分录屏软件仍能录到这些窗口。** 演示前，建议先写一段测试文字，用第二台设备查看观众实际看到的画面。详见[屏幕共享实测与限制](#屏幕共享实测与限制)。

![OffAir 0.8.0 的笔记和岛内工具选择器](docs/images/island-zh.png)

[安装](#安装) · [自动更新](#自动更新) · [快捷键](#快捷键) · [AI 工具](#ai-工具) · [命令行](#命令行) · [Swift 库](#库)

## 安装

[下载 0.8.0 安装包](https://github.com/Remyuu/OffAir/releases/download/0.8.0/OffAir-0.8.0-arm64.zip)。适用于 **Apple 芯片 Mac，macOS 13 或更高版本**。界面支持简体中文、英文和日文。

1. 保存需要保留的笔记和结果，退出旧版。从 0.8.0 以前的版本升级，需要手动安装一次。
2. 解压，把 **OffAir.app** 拖到“应用程序”并打开。发布包采用临时签名，未经 Apple 公证，macOS 可能会阻止首次打开。你也可以[从源码构建](#从源码构建)。
3. 把鼠标移到刘海处。没有刘海的屏幕上，灵动岛位于顶部正中。OffAir 没有程序坞图标或菜单栏图标。找不到岛时，再次打开应用，它会短暂展开。

### 自动更新

从 0.8.0 起，Apple 芯片标准版默认每天向 GitHub 检查一次更新。Sparkle 先验证更新清单的签名，随后在后台下载更新，并在解压前验证安装包签名。更新会在**退出 OffAir** 时安装。收起灵动岛或关闭主窗口后，应用仍在运行。

在灵动岛打开 **⋯ 更多 → 帮助**。检查更新时不会发送笔记、图片或模型密钥。

<img src="docs/images/updates-zh.png" width="430" alt="更多菜单与帮助子菜单，自动检查和退出时自动安装均已勾选">

| 菜单项 | 用法 |
|---|---|
| 检查更新… | 立即检查或查看待处理的更新。需要你确认时，⋯ 会变成下载箭头。 |
| 自动检查更新 | 关闭后仍可手动检查。 |
| 退出时自动安装更新 | 如果想先查看新版再决定是否安装，单独关闭这一项。开启自动检查后才可设置。 |

Intel 构建以及自定名称、图标或应用标识符的版本提供 GitHub 发布页链接，需手动更新。两个 Swift 库以及 `offair show`、`offair doctor` 等脚本命令都不会启动更新服务。[版本签名与发布流程](docs/RELEASING.md)

## 灵动岛与主窗口

点右上角的**四格按钮**选择工具，蓝色对勾标出当前工具。需要更大空间时，先选“主窗口”，再点工具。岛内和主窗口各自保留一份内容，可以同时查看两份笔记。

![收起的灵动岛与选择主窗口后的工具列表](docs/images/island-tools-zh.png)

- **查看与输入**。鼠标悬停时，键盘仍由原来的应用使用。点进文字区即可输入，按 Esc 或点别处交还键盘。点图钉可保持展开。
- **切换页面**。点左上角的返回箭头回到上一页。切换时保留笔记和队列，停止上一页的采集与批处理，并重新开启保护。关闭主窗口会清除各页的临时内容，请先保存或导出。
- **并排查看**。在 **⋯ → 窗口设置** 中新建独立窗口。如果收起的岛遮住了刘海旁的菜单，可关闭 **⋯ → 灵动岛设置 → 在摄像头两侧显示状态**。

### 快捷键

以下快捷键在 OffAir 接收键盘输入时生效。

| 按键 | 功能 |
|---|---|
| ⌘N · ⇧⌘N · ⌥⌘N | 分别在主窗口打开笔记、网页、AI 对话 |
| ⌃⌘N | 打开 AI 工作台 |
| ⇧⌘P · ⌘, | 分别打开插件商店、AI 设置 |
| ⇧⌘T | 保持灵动岛展开，或将当前窗口置顶 |
| ⇧⌘H | 切换当前窗口的屏幕共享保护 |
| ⌘W · ⌘Q | 前者关闭窗口或收起岛，后者退出 OffAir |

## AI 工具

打开 **⋯ → [AI 设置…](docs/images/settings-zh.png)**，粘贴 OpenAI API 密钥，按回车存入登录钥匙串。AI 对话、工作台和两款语音工具共用一个 GPT 模型。0.8.0 内置 15 个模型选项，默认选择 GPT-6.3 Astra。点“检查密钥和模型”后，账户列表中没有的型号会变灰，你可以自行切换。

**哪些数据会发出？** 应用会把请求直接发送给 OpenAI。请求可能包含对话历史、文本、图片、转成图片的 PDF 页面、语音转写和附加要求。屏幕共享保护不影响这些请求，调用 API 可能产生费用。详见[数据处理与模型设置](docs/AI.md)。

### AI 工作台

1. 选择翻译、摘要与待办、提取文字、润色改写、直接答案或分步讲解，也可以自定义任务。
2. 按 **⌘O** 导入图片、UTF-8 文本文件或 PDF，按 **⇧⌘V** 粘贴，按 **⇧⌘1** 框选屏幕区域。也可以点击相机按钮拍照。框选需要 macOS 14 或更高版本及录屏权限。全局选区快捷键默认关闭，可在 **⋯ → 灵动岛设置** 中开启。
3. 预览队列后点击开始。答题时短题每行一题，多行题用空行分隔。PDF 每页单独处理，也可选中 2–4 张待处理图片合并发送。队列最多 500 项，输入合计最多 160 MiB。开启自动处理后，导入成功后会直接发送新内容。
4. 处理过程中可停止、继续或重试失败项。请核对结果，再复制或导出 CSV。

![AI 工作台批量处理问题的界面，回答来自模拟服务](docs/images/workbench-zh.png)

[查看灵动岛中的精简工作台](docs/images/workbench-island-zh.png)

### 语音、用量与插件

- **实时语音翻译与面试问答**支持麦克风或系统声音，需要对应语言的本机语音识别资源和系统授权。模型接收转写文字以及你填写的背景信息。点停止、切换工具或关闭窗口会停止采集。
- **Token 用量**只统计本机 OffAir 发出的模型请求。点齿轮设置每百万 Token 的美元单价，即可估算费用。缺少用量或价格时，部分费用无法估算。
- **插件商店**可打开工具、管理可选工具和安装任务模板。可以导入[示例 JSON 模板](docs/plugins/checklist.json)。模板里的指令会随工作台请求发给模型，导入前请先阅读。[模板格式](docs/PLUGINS.md)

| 插件商店 | 实时语音翻译 |
|---|---|
| ![主窗口中的七款内置工具与三个任务模板](docs/images/store-zh.png) | ![天文社活动的英文转写与中文翻译](docs/images/voice-zh.png) |

[查看 Token 用量面板](docs/images/usage-zh.png)。截图由 OffAir 0.8.0 的原生界面生成，回答、语音转写和用量均使用模拟数据。

## 屏幕共享实测与限制

点状态标记查看当前窗口的保护情况。**绿色**表示系统窗口服务已确认设置，**橙色**表示保护已关闭，**红色**表示保护已开启但未能核实。OffAir 能向窗口服务查询 `NSWindow.sharingType` 的状态。要确认观众能看到什么，请检查实际共享画面或录制结果。

![关闭保护时的灵动岛和状态详情](docs/images/island-states-zh.png)

以下结果来自一台运行 macOS 27.2.1 的 Apple 芯片 MacBook Pro，测试时共享整个屏幕。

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

上表记录了早期版本的测试结果。会议软件使用普通窗口测试，采集接口还测试了灵动岛展开、收起和切换的过程。0.8.0 核对了系统窗口状态，未重新测试表中每款软件。

- 系统或录屏软件更新后，请重新测试。Apple 开发者论坛也有不同结果的报告（[讨论 792152](https://developer.apple.com/forums/thread/792152)、[讨论 859592](https://developer.apple.com/forums/thread/859592)）。
- 输入法候选窗、拖动时的预览和画中画由其他进程绘制，可能进入共享画面。旁观者和对准显示器的相机也能看到屏幕内容。
- OffAir 用应用名作为窗口标题，避免在共享软件的窗口列表中显示笔记内容。

[笔记窗口开启和关闭保护的对比](docs/images/windows-zh.png) · [测试方法与完整记录](docs/TESTED.md) · [窗口保护原理](docs/HOW-IT-WORKS.md)

## 从源码构建

需要 macOS 13 或更高版本，以及包含 Swift 工具链的 Xcode 或命令行工具。首次构建时 Swift Package Manager 会下载 Sparkle。

```bash
git clone https://github.com/Remyuu/OffAir.git
cd OffAir
scripts/make-app.sh
open build/OffAir.app
```

运行 `scripts/make-app.sh --install` 会将应用复制到 `/Applications`，并在有可写命令目录时创建 `offair` 链接。发布签名步骤见[发布说明](docs/RELEASING.md)。

## 命令行

如果你从 ZIP 安装了应用，可在当前终端会话中定义下面的函数。已有 `offair` 命令时跳过这一步。

```bash
offair() { /Applications/OffAir.app/Contents/MacOS/OffAir "$@"; }
```

用 `offair --version` 查看版本，用 `offair doctor --json` 检查系统是否接受窗口设置。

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
echo "Speaker notes" | offair show --json --fail-closed -
```

```json
{"event":"status","hidden":true,"level":"hidden","problems":[],"sharing_state":"none","window":26430}
{"event":"closed"}
```

核实到的状态每变一次，就多输出一行 `status`。`--fail-closed` 会在保护无法核实的期间把内容清空。命令行故意不提供“直接把文字写在参数里”的选项：参数对这台机器上的所有进程可见。全部选项见 `offair --help`。

`offair show` 用岛显示内容时，不会从当前应用手里拿走键盘。想看看你自己的录屏软件在岛展开、收起的瞬间表现如何，可以让它定时开合：`offair show --island --cycle 0.5 -`。

## 库

在 Swift Package Manager 中添加包依赖。使用窗口保护时，在目标中链接 `OffAir`，开发工具时再链接 `OffAirKit`。

```swift
.package(url: "https://github.com/Remyuu/OffAir.git", from: "0.8.0")
```

**为已有窗口请求保护。** 在窗口显示之前调用一次。

```swift
import OffAir

window.hideFromScreenSharing()

// 窗口上屏之后：系统怎么说？
window.isHiddenFromScreenSharing     // 窗口服务核实后为 true
```

**可以开关的窗口。** 部分系统上，重复切换同一个 `NSWindow` 的隐藏状态可能失败（见 [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md)）。`OffAirWindow`  在每次切换保护时会把内容移到新窗口，位置、工具栏和代理都不变。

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

原生工具通过 `OffAirKit` 的 `OffAirTool` 协议接入。在 [BuiltInTools.swift](Sources/OffAirApp/Tools/BuiltInTools.swift) 中登记工具类型，然后重新构建。下面是一个显示固定时间的最小示例。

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

请使用自己的名称和图标。打包脚本会检查已安装的应用、系统进程、[保留名称](scripts/reserved-names.txt)与图标来源。改名后的应用仍会出现在活动监视器和 `ps` 中。“关于”、`doctor` 和程序包内的 `OffAirVersion` 都会标明来源。使用 Swift 库的应用保留自己的身份。

## 目录

| 路径 | 内容 |
|---|---|
| `Sources/OffAir` | 库。除 AppKit、WebKit、SwiftUI 之外没有依赖。 |
| `Sources/OffAirKit` | 工具协议、清单、注册表和模型服务。 |
| `Sources/OffAirApp` | 应用和 `offair` 命令，建立在两者之上。自带的工具在 `Tools` 里。 |
| `Tests` | 直接向真实的窗口服务核对的测试，用 `scripts/test.sh` 运行。 |
| `scripts` | `make-app.sh` 打包应用，`make-icon.swift` 绘制图标，`package-release.sh` 生成签名发布包。 |
| `docs` | 工作原理、实测记录、怎样写一个工具，以及怎样接入模型。 |

运行 `scripts/test.sh --no-parallel` 执行测试。可用 `OFFAIR_LANG=zh-Hans`、`en` 或 `ja` 选择语言。请检查末尾的测试汇总。摄像头测试使用模拟输入。以下三项默认跳过。

| 环境变量 | 测试行为 |
|---|---|
| `OFFAIR_KEYBOARD_TEST=1` | 短暂接管键盘，测试期间请勿输入 |
| `OFFAIR_POINTER_TEST=1` | 在真实指针位置显示灵动岛 |
| `OFFAIR_KEYCHAIN_TEST=1` | 在登录钥匙串写入、读取、修改并删除临时条目，可能触发授权提示 |

## 许可

项目采用 [MIT 许可](LICENSE)。应用内附 Sparkle 的许可文件。
