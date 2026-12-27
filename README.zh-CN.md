# OffAir

[English](README.md) · **[下载 macOS 版 0.9.0](https://github.com/Remyuu/OffAir/releases/download/0.9.0/OffAir-0.9.0-arm64.zip)** · [更新说明](https://github.com/Remyuu/OffAir/releases/tag/0.9.0)

把提词稿、参考网页和 AI 工作台放在 Mac 屏幕顶部。鼠标悬停就能看笔记，点一下网格即可切换工具。截图答题、换模型、查本机 Token 用量都能在灵动岛里完成。

![左边是评审提纲，右边是在同一个岛里切换工具](docs/images/island-zh.png)

> OffAir 会请求 macOS 在屏幕共享时隐藏窗口。**部分录屏软件仍能录到内容。** 共享前请先用一段测试文字，在另一台设备上检查实际画面。[查看实测与限制](#共享屏幕前)

[开始使用](#开始使用) · [截图答题](#截图答题) · [用量](#用量) · [语音与模板](#语音与模板) · [命令行与开发](#命令行与开发)

## 开始使用

1. 下载适用于 **Apple 芯片、macOS 13 及以上** 的 ZIP。解压后将 OffAir.app 拖入「应用程序」并打开。应用使用临时签名，未经 Apple 公证，首次打开可能受系统限制。也可以[从源码构建](#从源码构建)。
2. 把鼠标移到摄像头附近。没有刘海的屏幕会在顶部中央显示一个小胶囊。OffAir 没有程序坞或菜单栏图标，找不到时可以再打开一次应用。
3. 点网格切换工具，点图钉保持展开。悬停时键盘焦点仍在原应用，点文字即可输入。笔记和网页无需 API 密钥。

默认在岛内打开工具、用量、插件商店和 AI 设置。要处理大量文件，先选「主窗口」，再点工具。岛内和主窗口各自保留内容，返回上一页可以继续之前的工作。**关窗或退出前请先保存笔记、导出结果**，临时队列不会跨重启保留。

![左侧为收起的灵动岛，右侧切换到主窗口模式](docs/images/island-tools-zh.png)

## 截图答题

在「⋯ → AI 设置」中粘贴 OpenAI API 密钥并按回车，密钥存入本机登录钥匙串。点「检查密钥和模型」可核对账户列出的模型。回到 AI 工作台，点左上角的模型名就能直接换模型。**切换只影响当前工作台之后提交的任务**，已提交的题目继续使用原模型。

| 设置默认模型 | 答题时切换模型 |
|---|---|
| ![岛内 API 设置与密钥检查](docs/images/settings-zh.png) | ![15 个模型在岛内排列，当前项带勾](docs/images/models-zh.png) |

截图需要 **macOS 14 及以上** 和屏幕录制权限。两种方式每次各截一张，截图时排除 OffAir 自身。

| 方式 | 工作台快捷键 | 截图之后 |
|---|---|---|
| 框选题目 | ⇧⌘1 | 拖出范围，预览后开始。开启「导入后自动答题」后直接提交。 |
| 全屏答题 | ⇧⌘2 | **立即将鼠标所在的整块屏幕提交给 OpenAI**，无需框选，即使关闭自动答题也会提交。 |

全屏前请先移开敏感信息。共享隐藏设置不限制发送给模型的内容，调用可能产生费用。[了解模型请求和数据处理](docs/AI.md)

| 选择截图范围 | 给两种截图分别设置全局快捷键 |
|---|---|
| ![框选题目和全屏答题两个入口](docs/images/capture-zh.png) | ![每种方式可以关闭或选两组按键之一](docs/images/shortcuts-zh.png) |

点工作台的键盘图标启用全局快捷键，默认均关闭。可沿用上表按键，也可改成 ⌃⌥1 和 ⌃⌥2。只要 OffAir 还在运行，切到其他应用、收起灵动岛或隐藏窗口后也能触发。当前获得焦点的工作台窗口优先接收截图，否则送到岛内工作台。

### 管理多道题

点底部的题号跳到指定题目。截错了，点垃圾桶删掉当前题。主窗口支持多选后按 Delete。删除正在处理的题会取消本地请求，已经发出的请求仍可能计费。

<img src="docs/images/workbench-island-zh.png" width="540" alt="在岛内查看第 1 道题的答案、模型与删除按钮">

用 ⌘O 导入图片、PDF 或 UTF-8 文本，也能用 ⇧⌘V 粘贴。短题每行一题，多行题之间留空行。PDF 每页单独处理，可选中 2 至 4 张待处理图片合并提交。队列上限为 500 项、总计 160 MiB。支持停止、继续、重试失败项和导出 CSV。复制或导出前请核对答案。

![主窗口中的四道题、原题、答案和导出操作](docs/images/workbench-zh.png)

## 用量

点网格右上角的「用量」。默认显示本机已同步的各应用用量，可以按应用和时间筛选。色带展示输入、输出、缓存读取和写入的占比。点选 Tokens、请求或费用切换折线，悬停查看各时段数值。

| 本机用量 | OffAir API |
|---|---|
| ![本机 30 天总量、缓存命中率、分段占比和趋势](docs/images/usage-zh.png) | ![OffAir 自身的请求、输入输出和费用摘要](docs/images/api-usage-zh.png) |

本机页只读本地已有的兼容用量记录，打开时读取，显示期间每分钟刷新一次，也可手动刷新。未同步的应用不会计入，找不到数据时会提示。OffAir API 只记本应用的调用，齿轮里可设置模型单价。两份统计分开显示，费用仅供估算。

## 语音与模板

| 插件商店 | 实时语音翻译 |
|---|---|
| ![六个内置工具和三个可安装模板](docs/images/store-zh.png) | ![便携阅读灯评审的双语对话](docs/images/voice-zh.png) |

- 实时语音翻译和面试问答可用麦克风或系统声音。所选语言需支持本机语音识别。停顿或识别结束后，转写文字和你填写的背景信息会发送给模型。点「停止」或切换工具即可停止监听。
- 商店可以管理工具，也能将常用指令装成工作台模板。导入前请阅读指令。[示例 JSON](docs/plugins/checklist.json) · [模板格式](docs/PLUGINS.md)

## 共享屏幕前

点左上角的小眼睛检查当前窗口。**绿色**表示窗口服务确认了隐藏设置，**橙色**表示允许共享，**红色**表示无法确认保护。交互界面在保护校验失败时会遮住内容。

![橙色共享提示和绿色保护详情](docs/images/island-states-zh.png)

在此前的 macOS 27.2.1 测试中，Zoom、Teams、浏览器共享和 ScreenCaptureKit 未录到受保护的测试窗口，使用 `CGDisplayStream` 或 `AVCaptureScreenInput` 则能录到。输入法候选框、拖动预览和画中画等其他进程绘制的内容也可能出现。更换系统或会议软件后请重新测试。

[窗口状态对比](docs/images/windows-zh.png) · [实测记录](docs/TESTED.md) · [实现原理](docs/HOW-IT-WORKS.md)

## 常用操作与更新

| 更多 | 帮助与更新 |
|---|---|
| ![岛内常用操作面板](docs/images/more-zh.png) | ![在帮助页检查更新和设置自动安装](docs/images/updates-zh.png) |

OffAir 获得键盘焦点时，⌘N 打开笔记，⇧⌘N 打开网页，⌃⌘N 打开工作台，⇧⌘P 打开商店，⌘, 打开 AI 设置。⇧⌘T 固定岛或置顶窗口，⇧⌘H 切换共享隐藏，⌘W 收起或关窗，⌘Q 退出。

从 0.8.0 起，标准 Apple 芯片版默认每天检查更新，验证签名后在退出时安装。收起岛和关窗都会让应用继续运行。可在「⋯ → 帮助」手动检查或调整自动更新。更早的版本和自定义构建请手动更新。[发布与签名](docs/RELEASING.md)

## 命令行与开发

从 ZIP 安装且没有 `offair` 命令时，可在当前终端执行第一行。

```bash
offair() { /Applications/OffAir.app/Contents/MacOS/OffAir "$@"; }
offair --version
offair doctor --json
pbpaste | offair show --island --on-top -
tail -f build.log | offair show --follow --read-only
offair show --file notes.rtf --frame 1000,80,480,360 --on-top
offair show --url localhost:3000
echo "演示提纲" | offair show --json --fail-closed -
```

用标准输入传入正文，避免文字出现在进程参数里。`--json` 逐行输出状态变化，`--fail-closed` 在保护无法确认时遮住内容。`offair --help` 列出所有选项。

### 从源码构建

安装 Xcode 或命令行工具。首次构建时 Swift Package Manager 会下载 Sparkle。

```bash
git clone https://github.com/Remyuu/OffAir.git
cd OffAir
scripts/make-app.sh
open build/OffAir.app
scripts/test.sh --no-parallel
```

使用 `scripts/make-app.sh --install` 安装到「应用程序」，脚本会在可写的受支持目录中创建命令链接。设置 `OFFAIR_LANG` 为 `zh-Hans`、`en` 或 `ja` 可以指定语言。

[Swift 库与自定义构建](docs/Library.zh-CN.md) · [原生工具接口](docs/TOOLS.md) · [MIT 许可](LICENSE)

截图来自 OffAir 0.9.0 的原生界面。笔记、答题、语音和用量均采用演示数据。
