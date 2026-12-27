import Foundation
import OffAirKit

/// The app's own strings in English, Simplified Chinese and Japanese.
/// The system picks the language; set OFFAIR_LANG=en|zh-Hans|ja to override.
enum Strings {
    private enum Language: String { case en, zh = "zh-Hans", ja }

    private static let language: Language = {
        if let forced = ProcessInfo.processInfo.environment["OFFAIR_LANG"], let l = Language(rawValue: forced) { return l }
        let pick = Bundle.preferredLocalizations(from: ["en", "zh-Hans", "ja"], forPreferences: Locale.preferredLanguages).first
        return pick.flatMap(Language.init(rawValue:)) ?? .en
    }()

    static func tr(_ en: String, _ zh: String, _ ja: String) -> String {
        switch language {
        case .en: return en
        case .zh: return zh
        case .ja: return ja
        }
    }

    /// The project's own name. A build under another name still says where it comes from.
    static let projectName = "OffAir"
    static let projectURL = URL(string: "https://github.com/Remyuu/OffAir")!

    /// The name the app shows in its menu, its About panel and its window titles: the name of its bundle.
    /// `scripts/make-app.sh` can give the bundle another name. Without a bundle, as under tests, it is "OffAir".
    static let appName = appName(from: bundleInfo(executable: Bundle.main.executableURL))

    /// The Info.plist of the app bundle that holds the executable. `Bundle.main` does not find it when the
    /// executable was started through a link, and the command that `make-app.sh --install` sets up is a link.
    static func bundleInfo(executable: URL?) -> [String: Any]? {
        if let macOS = executable?.resolvingSymlinksInPath().deletingLastPathComponent(), macOS.lastPathComponent == "MacOS" {
            let contents = macOS.deletingLastPathComponent()
            if contents.lastPathComponent == "Contents", let info = Bundle(url: contents.deletingLastPathComponent())?.infoDictionary {
                return info
            }
        }
        return Bundle.main.infoDictionary
    }

    static func appName(from info: [String: Any]?) -> String {
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            if let name = (info?[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        }
        return projectName
    }

    /// One line that says what this build is, whatever it is called.
    static func identity(appName: String = appName) -> String {
        appName == projectName ? "\(projectName) \(offairVersion)" : "\(appName), built from \(projectName) \(offairVersion)"
    }

    static let builtFrom = tr("Built from \(projectName)", "基于 \(projectName) 构建", "\(projectName) をもとにビルド")

    // Menus
    static let about = tr("About \(appName)", "关于 \(appName)", "\(appName) について")
    static let hideApp = tr("Hide \(appName)", "隐藏 \(appName)", "\(appName) を隠す")
    static let hideOthers = tr("Hide Others", "隐藏其他", "ほかを隠す")
    static let showAll = tr("Show All", "全部显示", "すべてを表示")
    static let quit = tr("Quit \(appName)", "退出 \(appName)", "\(appName) を終了")
    static let file = tr("File", "文件", "ファイル")
    static let newNote = tr("New Note", "新建笔记", "新規メモ")
    static let newWeb = tr("New Web Window", "新建网页窗口", "新規 Web ウインドウ")
    static let insertFile = tr("Insert File…", "插入文件…", "ファイルを挿入…")
    static let saveAs = tr("Save Note As…", "笔记另存为…", "メモを別名で保存…")
    static let closeWindow = tr("Close Window", "关闭窗口", "ウインドウを閉じる")
    static let edit = tr("Edit", "编辑", "編集")
    static let undo = tr("Undo", "撤销", "取り消す")
    static let redo = tr("Redo", "重做", "やり直す")
    static let cut = tr("Cut", "剪切", "カット")
    static let copy = tr("Copy", "拷贝", "コピー")
    static let paste = tr("Paste", "粘贴", "ペースト")
    static let selectAll = tr("Select All", "全选", "すべてを選択")
    static let find = tr("Find…", "查找…", "検索…")
    static let format = tr("Format", "格式", "フォーマット")
    static let bigger = tr("Bigger", "放大", "大きく")
    static let smaller = tr("Smaller", "缩小", "小さく")
    static let bold = tr("Bold", "粗体", "ボールド")
    static let view = tr("View", "显示", "表示")
    static let hideFromSharing = tr("Hide from Screen Sharing", "不在屏幕共享中显示", "画面共有に表示しない")
    static let keepOnTop = tr("Keep on Top", "保持在最前", "常に手前に表示")
    static let window = tr("Window", "窗口", "ウインドウ")
    static let minimize = tr("Minimize", "最小化", "しまう")
    static let zoom = tr("Zoom", "缩放", "拡大／縮小")
    static let help = tr("Help", "帮助", "ヘルプ")
    static let helpOnline = tr("OffAir on GitHub", "GitHub 上的 OffAir", "GitHub の OffAir")
    static let releases = tr("View Releases on GitHub", "在 GitHub 查看版本", "GitHub でリリースを表示")
    static let checkUpdates = tr("Check for Updates…", "检查更新…", "アップデートを確認…")
    static let checkAutomatically = tr("Check Automatically", "自动检查更新", "自動でアップデートを確認")
    static let installAutomatically = tr("Install Updates on Quit", "退出时自动安装更新", "終了時にアップデートを自動インストール")
    static let updateAvailable = tr("Update Available…", "有新版本…", "アップデートがあります…")

    // Status pill
    static let pillHidden = tr("Hidden from sharing", "共享中不可见", "共有に映りません")
    static let pillVisible = tr("Visible in sharing", "共享中可见", "共有に映ります")
    static let pillFailing = tr("Not protected", "保护未生效", "保護されていません")

    // Details popover
    static let titleHidden = tr("This window stays out of screen sharing",
                                "这个窗口不会出现在屏幕共享里",
                                "このウインドウは画面共有に映りません")
    static let titleVisible = tr("This window shows up in screen sharing",
                                 "这个窗口会出现在屏幕共享里",
                                 "このウインドウは画面共有に映ります")
    static let titleFailing = tr("Protection is not working",
                                 "保护没有生效",
                                 "保護が機能していません")
    static let bodyScope = tr(
        "You keep seeing it on your own display. Meeting apps and browsers that capture through ScreenCaptureKit leave it out.",
        "你自己的屏幕上照常看得到。通过 ScreenCaptureKit 采集画面的会议软件和浏览器不会拍到它。",
        "自分の画面にはそのまま表示されます。ScreenCaptureKit で画面を取り込む会議アプリやブラウザには映りません。")
    static let bodyLimits = tr(
        "Recorders that use the older capture interfaces still record it, and so does a camera pointed at your screen. Try it with your own software before you rely on it.",
        "仍在使用旧采集接口的录屏软件照样录得到，对着屏幕拍的相机也一样。正式使用前，请先用你自己的软件试一次。",
        "古いキャプチャ API を使う録画ソフトには映ります。画面に向けたカメラにも映ります。頼る前に、お使いのソフトで一度お試しください。")
    static let switchLabel = tr("Hide from screen sharing", "不在屏幕共享中显示", "画面共有に表示しない")
    static let verified = tr("Confirmed by the window server", "已向系统的窗口服务核实", "ウインドウサーバで確認済み")
    static let learnMore = tr("How it works and what it cannot do", "工作原理和做不到的事", "仕組みとできないこと")
    static let problemNotApplied = tr("The system still treats this window as shareable.",
                                      "系统仍然把这个窗口当作可共享的。",
                                      "システムはこのウインドウをまだ共有可能として扱っています。")
    static func problemAuxiliary(_ n: Int) -> String {
        tr("\(n) other window(s) of this app, such as a menu or dialog, can be captured.",
           "本应用还有 \(n) 个别的窗口（菜单或对话框）可以被拍到。",
           "このアプリのほかのウインドウ（メニューやダイアログ）\(n) 個が取り込まれる状態です。")
    }

    // In the window
    static let bannerVisible = tr("Everyone watching your screen can see this window",
                                  "正在看你屏幕的人看得到这个窗口",
                                  "画面を見ている全員にこのウインドウが見えています")
    static let notePlaceholder = tr("Type, paste or drop what should stay out of your screen share.",
                                    "把不想出现在屏幕共享里的内容写在、粘贴或拖到这里。",
                                    "画面共有に映したくない内容を、ここに入力、ペースト、またはドロップしてください。")
    static let addressPlaceholder = tr("Enter a web address", "输入网址", "Web アドレスを入力")
    static let webEmpty = tr("Open a page that should stay out of your screen share",
                             "打开一个不想出现在屏幕共享里的网页",
                             "画面共有に映したくないページを開きます")
    static let tipBack = tr("Back", "后退", "戻る")
    static let tipForward = tr("Forward", "前进", "進む")
    static let tipReload = tr("Reload", "重新载入", "再読み込み")
    static let tipPin = tr("Keep on top", "保持在最前", "常に手前に表示")
    static let tipStatus = tr("Show protection details", "查看保护详情", "保護の詳細を表示")
    static let savedNoteName = tr("Note", "笔记", "メモ")

    // The island
    static let chipHidden = tr("Hidden", "已隐藏", "非表示")
    static let chipVisible = tr("Visible", "共享可见", "共有に表示")
    static let chipFailing = tr("At risk", "未生效", "保護なし")
    static let tipShowWeb = tr("Show the web page", "切换到网页", "Web ページを表示")
    static let tipShowNote = tr("Show the note", "切换到笔记", "メモを表示")
    static let keepOpen = tr("Keep Open", "保持展开", "開いたままにする")
    static let tipKeepOpen = tr("Keep open", "保持展开", "開いたままにする")
    static let showStateWhenClosed = tr("Show State Beside the Camera", "在摄像头两侧显示状态", "カメラの両側に状態を表示")
    static let tipMore = tr("More", "更多", "その他")
    static let size = tr("Size", "大小", "サイズ")
    static let sizeSmall = tr("Small", "小", "小")
    static let sizeMedium = tr("Medium", "中", "中")
    static let sizeLarge = tr("Large", "大", "大")
    static let newNoteWindow = tr("New Note Window", "新建笔记窗口", "新規メモウインドウ")

    // Tools. The app's own two keep the wording they always had; any other tool is named by its manifest.
    static let tool = tr("Tool", "工具", "ツール")
    static let tipTools = tr("Switch tool", "切换工具", "ツールを切り替え")
    static let islandTools = tr("Switch Tool", "岛内切换", "ノッチ内")
    static let workspace = tr("Main Window", "主窗口", "メイン画面")
    static let closeTools = tr("Close tool picker", "收起工具面板", "ツール一覧を閉じる")
    static let paletteStore = tr("Plugins", "插件商店", "ストア")
    static let paletteUsage = tr("Usage", "用量", "使用量")
    static let islandOptions = tr("Island Settings", "灵动岛设置", "ノッチの設定")
    static let windowOptions = tr("Window Settings", "窗口设置", "ウインドウの設定")
    static let toolActions = tr("Tool Actions", "工具操作", "ツールの操作")

    /// Keep the smallest island legible. Tooltips and VoiceOver use the full names.
    static func paletteName(_ tool: ToolManifest) -> String {
        switch tool.id {
        case "web": return tr("Web", "网页", "Web")
        case "solve": return tr("Workbench", "AI 工作台", "AI タスク")
        case "translate": return tr("Translate", "语音翻译", "音声翻訳")
        case "interview": return tr("Interview", "面试问答", "面接支援")
        default: return tool.localizedName
        }
    }

    static func tipShow(_ tool: ToolManifest) -> String {
        switch tool.id {
        case "note": return tipShowNote
        case "web": return tipShowWeb
        default:
            let name = tool.localizedName
            return tr("Show \(name)", "切换到\(name)", "\(name)を表示")
        }
    }

    static func newWindow(_ tool: ToolManifest) -> String {
        switch tool.id {
        case "note": return newNoteWindow
        case "web": return newWeb
        default:
            let name = tool.localizedName
            return tr("New \(name) Window", "新建\(name)窗口", "新規\(name)ウインドウ")
        }
    }
    // Models
    static let aiSettings = tr("AI Settings…", "AI 设置…", "AI 設定…")
    static let chatPrompt = tr("Ask a question", "输入问题", "質問を入力")
    static let tipSend = tr("Send", "发送", "送信")
    static let tipStop = tr("Stop", "停止", "停止")
    static let newConversation = tr("New Conversation", "新对话", "新規会話")
    static func chatEmpty(service: String, model: String) -> String {
        tr("What you type here is sent to \(service), model \(model), with your own key. The conversation is not saved.",
           "你在这里输入的内容，会用你自己的密钥发给 \(service)（模型 \(model)）。对话不会保存。",
           "ここに入力した内容は、自分のキーで \(service)（モデル \(model)）に送られます。会話は保存されません。")
    }
    static let chatNoKey = tr("No key yet. Choose AI Settings (⌘,) and enter one.",
                              "还没有密钥。打开“AI 设置”（⌘,）填一个。",
                              "キーがまだありません。「AI 設定」（⌘,）で入力してください。")
    static let chatNoService = tr("No service is set up.", "还没有可用的服务。", "利用できるサービスがありません。")
    static let chatRefused = tr("The service declined to answer this.", "服务拒绝回答这个问题。", "サービスがこの質問への回答を断りました。")
    static let chatCutOff = tr("The answer was cut off at the length limit.", "回答达到长度上限，被截断了。", "回答は長さの上限で打ち切られました。")
    // AI workbench
    static let taskOptions = tr("Instructions and automation", "备注与自动处理", "指示と自動実行")
    static let taskQuestion = tr("Question", "原题", "問題")
    static let taskOriginal = tr("Source", "原文", "原文")
    static let taskReady = tr("Ready", "就绪", "準備完了")
    static let taskCaptureQuestion = tr("Capture a question   ⇧⌘1", "框选题目   ⇧⌘1", "問題を選択   ⇧⌘1")
    static let taskTranslation = tr("Translate into English unless another target is specified.", "请翻译为中文，另有目标语言要求时以要求为准。", "指定がなければ日本語に翻訳してください。")
    static let taskSummary = tr("Summarize in English.", "请用中文概括要点并列出待办。", "日本語で要約し、タスクを列挙してください。")
    static let taskCustom = tr("Enter a task to apply to every item", "输入要对每项执行的任务", "各項目への指示を入力")
    static let taskStart = tr("Run", "开始处理", "実行")
    static let taskResult = tr("Result", "结果", "結果")
    static let taskAuto = tr("Auto-run on import", "导入后自动处理", "追加時に自動実行")
    static let taskAutoShort = tr("Auto", "自动", "自動")
    static let taskRegion = tr("Select Area", "截取选区", "範囲を選択")
    static let taskRegionError = tr("Could not capture the selected area.", "无法截取该选区。", "範囲を取得できません。")
    static let taskPermission = tr("Allow screen recording in System Settings to capture an area.", "请在系统设置中允许录屏，再截取选区。", "システム設定で画面収録を許可してください。")
    static let taskRegionOS = tr("Area capture requires macOS 14 or later.", "选区截图需要 macOS 14 或更新版本。", "範囲の取得には macOS 14 以降が必要です。")
    static let taskSelectHint = tr("Drag to capture an area. Escape cancels.", "拖动框选要截取的区域，按 Esc 取消", "ドラッグで範囲を選択、Esc でキャンセル")
    static let taskShortcut = tr("Global Area Shortcut  ⇧⌘1", "全局选区快捷键  ⇧⌘1", "範囲選択ショートカット  ⇧⌘1")
    static let taskConflict = tr("Shortcut unavailable", "快捷键不可用", "ショートカットを使用できません")
    static let taskPrevious = tr("Previous item", "上一项", "前へ")
    static let taskNext = tr("Next item", "下一项", "次へ")
    static let taskAttach = tr("Combine images", "多图合并", "画像をまとめる")
    static let taskGroupHint = tr("Select 2–4 queued pictures to send as one request.", "选择 2–4 张待处理的图片，合为一次请求。", "待機中の画像を2〜4枚選択して1件にまとめます。")
    static let taskGroup = tr("Image group", "组合图片", "画像グループ")
    static let taskPage = tr("Next image", "切换图片", "次の画像")
    static let taskPaste = tr("Paste", "粘贴", "貼り付け")
    static let taskInput = tr("Paste or select an area. Choose a task before importing.", "选好任务，再粘贴内容或截取选区。", "タスクを選んでから貼り付けるか範囲を選択します。")
    static let taskTip = tr("Images, PDF, TXT or pasted text", "支持图片、PDF、TXT 或粘贴文本", "画像、PDF、TXT、テキストに対応")
    static let solveImagePlaceholder = tr("Drop images, PDFs or TXT files here.\nPaste a list or take a photo.",
                                          "把图片、PDF 或 TXT 拖到这里\n也可以粘贴题目列表或拍照",
                                          "画像・PDF・TXT をドロップ\n問題の貼り付けや撮影もできます")
    static let solveChooseImage = tr("Import…", "导入文件…", "読み込む…")
    static let solvePaste = taskPaste
    static let solveCamera = tr("Camera", "摄像头", "カメラ")
    static let solveTakePhoto = tr("Take Photo", "拍照", "撮影")
    static let solveStopCamera = tr("Stop Camera", "关闭摄像头", "カメラを停止")
    static let solveClear = tr("Clear All", "清空", "全消去")
    static let solveNewQuestion = tr("New Batch", "新建批次", "新しい一括解答")
    static let solveAction = tr("Start", "开始答题", "解答開始")
    static let solveStop = tr("Stop", "停止", "停止")
    static let solveNotePlaceholder = tr("Instructions for every item (optional)", "统一要求或翻译目标语言（可选）", "全問に共通の指示（任意）")
    static func solveEmpty(service: String, model: String) -> String {
        tr("Use one line per question or a blank line between longer questions. Each image or PDF page makes one request to \(service) (\(model)).",
           "短题每行一题，多行题之间留空行。每道文本题、每张图片或每页 PDF 各向 \(service)（\(model)）发送一次请求。",
           "短い問題は1行ずつ、複数行の問題は空行で区切ります。各問題・画像・PDF の各ページを \(service)（\(model)）へ個別に送信します。")
    }
    static func solveReady(service: String, model: String) -> String {
        tr("Start sends the queued items to \(service) (\(model)) one at a time. Your API usage may incur charges.",
           "开始后会依次发给 \(service)（\(model)）。每次调用可能产生费用。",
           "開始すると \(service)（\(model)）に順次送信します。API の利用料がかかる場合があります。")
    }
    static let solveNoImage = tr("Add questions first.", "请先添加题目。", "問題を追加してください。")
    static let solveImageUnreadable = tr("No readable questions found.", "未读到可用的题目。", "読み込める問題がありません。")
    static let batchQueue = tr("Queue", "任务队列", "一覧")
    static let batchBlank = tr("No items yet", "尚未添加内容", "項目はありません")
    static let batchClipboard = tr("Pasted image", "粘贴的图片", "貼り付けた画像")
    static let batchPhoto = tr("Photo", "拍摄的题目", "撮影した問題")
    static let batchRemove = tr("Remove", "移除所选", "削除")
    static let batchRedo = tr("Run Again", "重新处理", "再実行")
    static let batchRetry = tr("Retry", "重试未完成项", "再試行")
    static let batchResume = tr("Resume", "继续", "再開")
    static let batchCopy = tr("Copy", "复制结果", "コピー")
    static let batchCopyAll = tr("Copy All", "复制全部结果", "すべてコピー")
    static let batchCopied = tr("Copied", "已复制", "コピー済み")
    static let batchExport = tr("Export CSV…", "导出 CSV…", "CSV に書き出す…")
    static let batchSaved = tr("CSV exported", "已导出 CSV", "CSV を書き出しました")
    static let batchSaveFailed = tr("Cannot write the CSV file.", "无法写入 CSV 文件。", "CSV を保存できません。")
    static let batchAuto = tr("Auto-start on import", "导入后自动答题", "追加時に自動解答")
    static let batchAutoHint = tr("New items go directly to the selected service. API charges may apply.",
                                  "新题会直接发给所选服务，可能产生 API 费用。",
                                  "追加した問題を選択中のサービスへ直接送信します。料金がかかる場合があります。")
    static let batchAnswer = tr("Answer", "答案", "解答")
    static let batchWaiting = tr("Queued", "待处理", "待機中")
    static let batchAnswering = tr("Running…", "处理中…", "実行中…")
    static let batchComplete = tr("Done", "已完成", "完了")
    static let batchStopped = tr("Stopped", "已停止", "停止中")
    static let batchFailed = tr("Failed", "失败", "失敗")
    static let batchRefused = tr("Declined", "拒答", "回答拒否")
    static let batchTruncated = tr("Cut short", "已截断", "途中終了")
    static let batchReading = tr("Importing…", "正在导入…", "読み込み中…")
    static let batchChanged = tr("Service or model changed. Review the destination before resuming.",
                                 "服务或模型已更改，请核对后继续。", "サービスまたはモデルが変わりました。送信先を確認してから再開してください。")
    static let batchEmptyAnswer = tr("The model returned an empty answer.", "模型返回了空答案。", "モデルの解答が空です。")
    static let batchFull = tr("Queue limit reached (500 items or 160 MiB). Remaining items were skipped.",
                              "队列已达 500 项或 160 MiB 上限，其余内容未导入。",
                              "上限（500 件または 160 MiB）に達しました。残りは読み込まれませんでした。")
    static let batchColumns = [tr("No.", "序号", "番号"), tr("Input", "输入内容", "入力"),
                               tr("Task", "任务", "タスク"), tr("Status", "状态", "状態"), taskResult, tr("Details", "说明", "詳細")]
    static func batchSkipped(_ n: Int) -> String {
        tr("Skipped \(n) unreadable items.", "已跳过 \(n) 个无法读取的项目。", "読み込めない \(n) 件をスキップしました。")
    }
    static func batchProgress(_ done: Int, _ total: Int, _ review: Int) -> String {
        let summary = tr("\(done)/\(total) done", "已完成 \(done)/\(total)", "\(done)/\(total) 件完了")
        return review == 0 ? summary : summary + tr(" · \(review) to review", " · \(review) 待检查", " · 要確認 \(review)")
    }
    static let solveCameraUnavailable = tr("No camera was found.", "没有找到摄像头。", "カメラが見つかりません。")
    static let solveCameraNotAuthorized = tr("Camera access is not allowed. Allow it in System Settings › Privacy & Security › Camera.",
                                             "没有摄像头权限。请在系统设置 › 隐私与安全性 › 摄像头里允许。",
                                             "カメラへのアクセスが許可されていません。システム設定 › プライバシーとセキュリティ › カメラで許可してください。")
    static let solveCameraFailed = tr("The camera could not start.", "摄像头没能启动。", "カメラを起動できませんでした。")
    static let solvePhotoFailed = tr("The camera did not give a picture.", "摄像头没有给出照片。", "カメラから写真を取得できませんでした。")
    static let keyLabel = tr("OpenAI API key", "OpenAI API 密钥", "OpenAI API キー")
    static let modelLabel = tr("GPT model", "GPT 模型", "GPT モデル")
    static let modelScope = tr("\(OpenAIProvider.suggestedModels.count) models · All AI tools",
                               "共 \(OpenAIProvider.suggestedModels.count) 款 · 所有 AI 工具共用",
                               "全 \(OpenAIProvider.suggestedModels.count) 種類 · 全 AI ツール共通")
    static let keyPlaceholder = tr("Paste your key and press Return to save", "粘贴密钥，按回车保存", "キーをペーストして Return で保存")
    static let keyStored = tr("Saved in Keychain", "已存入钥匙串", "キーチェーンに保存済み")
    static let keyMissing = tr("No key saved", "未保存密钥", "キー未保存")
    static let keyFormat = tr("Enter an OpenAI API key.", "请输入 OpenAI API 密钥。", "OpenAI API キーを入力してください。")
    static let keyUnreadable = tr("The key could not be read from the keychain.", "无法从钥匙串读取密钥。", "キーチェーンからキーを読み出せませんでした。")
    static let removeKey = tr("Remove Key", "移除密钥", "キーを削除")
    static let checkKey = tr("Check key and models", "检查密钥和模型", "キーとモデルを確認")
    static let checking = tr("Checking with OpenAI…", "正在向 OpenAI 查询…", "OpenAI に確認中…")
    static func keyAccepted(_ count: Int) -> String {
        tr("OpenAI lists \(count) of \(OpenAIProvider.suggestedModels.count) models for this key.",
           "密钥有效，账户支持其中 \(count) 款模型。",
           "キーは有効です。対応モデルが \(count) 件あります。")
    }
    static let modelNotListed = tr("This key doesn’t list the current model. Choose another model.",
                                   "此密钥未列出当前模型，请换一个可用型号。",
                                   "このキーの一覧にないモデルです。別のモデルを選んでください。")
    static let noMatchingModels = tr("OpenAI accepted the key but listed no supported GPT models.",
                                     "密钥有效，但账户没有列出 OffAir 支持的 GPT 模型。",
                                     "キーは有効ですが、対応する GPT モデルが見つかりません。")
    static func modelTitle(_ id: String) -> String {
        switch id {
        case "gpt-6.3-astra": return "GPT-6.3 Astra  ·  " + tr("Complex reasoning", "复杂推理", "高度な推論")
        case "gpt-6.2-sol": return "GPT-6.2 Sol  ·  " + tr("Everyday tasks", "日常通用", "日常の作業")
        case "gpt-6.1-terra": return "GPT-6.1 Terra  ·  " + tr("Vision and writing", "读图与写作", "画像理解と文章作成")
        case "gpt-6-luna": return "GPT-6 Luna  ·  " + tr("Low-cost batches", "低成本批量处理", "低コストの一括処理")
        default:
            let parts = id.split(separator: "-", maxSplits: 2)
            guard parts.count == 3 else { return id.uppercased() }
            let edition = parts[2] == "mini" ? "mini" : parts[2].capitalized
            return "GPT-\(parts[1]) \(edition)"
        }
    }
    static let settingsNote = tr(
        "Your key stays in your login keychain. Requests go directly to OpenAI. Model access and charges depend on your API account.",
        "密钥保存在本机登录钥匙串中。请求直接发送给 OpenAI，可用模型和费用取决于你的 API 账户。",
        "キーはログインキーチェーンに保存されます。リクエストは OpenAI に直接送信され、利用できるモデルと料金は API アカウントによって異なります。")

    /// Why a request to a model failed, in the user's language. A message that comes from the service is passed on as it is.
    static func describe(_ error: Error) -> String {
        guard let error = error as? AIError else { return "\(error)" }
        func with(_ text: String, _ detail: String) -> String { detail.isEmpty ? text : text + " " + detail }
        switch error {
        case .missingKey:
            return chatNoKey
        case .noProvider, .notDeclared:
            return chatNoService
        case .unreadableKey:
            return keyUnreadable
        case .rejectedKey:
            return tr("The service did not accept the key.", "服务没有接受这个密钥。", "サービスがキーを受け付けませんでした。")
        case .rateLimited(let detail):
            return with(tr("Too many requests, or the account's limit is reached.", "请求太多，或账户额度已用完。", "リクエストが多すぎるか、アカウントの上限に達しました。"), detail)
        case .overloaded:
            return tr("The service is busy. Try again in a moment.", "服务繁忙，请稍后再试。", "サービスが混み合っています。少し待ってからやり直してください。")
        case .invalidRequest(let detail):
            return with(tr("The service did not accept the request.", "服务没有接受这个请求。", "サービスがリクエストを受け付けませんでした。"), detail)
        case .service(let status, let detail):
            return with(tr("The service failed (\(status)).", "服务出错（\(status)）。", "サービスでエラーが起きました（\(status)）。"), detail)
        case .network(let detail):
            return with(tr("The service could not be reached.", "连接不上服务。", "サービスに接続できませんでした。"), detail)
        case .interrupted:
            return tr("The answer stopped before it was over.", "回答没有结束就中断了。", "回答が途中で止まりました。")
        }
    }

    static let bannerVisibleIsland = tr("Everyone watching your screen can see this",
                                        "正在看你屏幕的人看得到这里的内容",
                                        "画面を見ている全員にこの内容が見えています")
}
