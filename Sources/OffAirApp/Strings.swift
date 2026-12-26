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

    private static func tr(_ en: String, _ zh: String, _ ja: String) -> String {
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
    // Question Helper
    static let solveImagePlaceholder = tr("Drop a picture of a question here, paste one, or use the camera.",
                                          "把题目照片拖到这里、粘贴一张，或用摄像头拍一张。",
                                          "問題の写真をここにドロップ、ペースト、またはカメラで撮影してください。")
    static let solveChooseImage = tr("Choose Image…", "选择图片…", "画像を選択…")
    static let solvePaste = tr("Paste", "粘贴", "ペースト")
    static let solveCamera = tr("Camera", "摄像头", "カメラ")
    static let solveTakePhoto = tr("Take Photo", "拍照", "撮影")
    static let solveStopCamera = tr("Stop Camera", "关闭摄像头", "カメラを停止")
    static let solveClear = tr("Clear", "清除", "クリア")
    static let solveNewQuestion = tr("New Question", "新题目", "新しい問題")
    static let solveAction = tr("Solve", "解答", "解答")
    static let solveStop = tr("Stop", "停止", "停止")
    static let solveQuick = tr("Answer", "直接答案", "答えだけ")
    static let solveExplain = tr("Explain", "分步讲解", "解説")
    static let solveNotePlaceholder = tr("Optional: what to solve, or how to answer", "可选：要解什么，或怎么答", "任意：解く内容や答え方")
    static func solveEmpty(service: String, model: String) -> String {
        tr("Drop, paste or take a picture of a question. It is sent to \(service), model \(model), with your own key. Nothing is saved.",
           "把题目照片拖进来、粘贴或用摄像头拍一张。图片会用你自己的密钥发给 \(service)（模型 \(model)）。不会保存。",
           "問題の写真をドロップ、ペースト、またはカメラで撮影してください。画像は自分のキーで \(service)（モデル \(model)）に送られます。保存されません。")
    }
    static func solveReady(service: String, model: String) -> String {
        tr("Press Solve to send this picture to \(service), model \(model), with your own key. Nothing is saved.",
           "按“解答”，这张图片会用你自己的密钥发给 \(service)（模型 \(model)）。不会保存。",
           "「解答」を押すと、この画像が自分のキーで \(service)（モデル \(model)）に送られます。保存されません。")
    }
    static let solveNoImage = tr("Choose a picture of a question first.", "先选一张题目图片。", "まず問題の画像を選んでください。")
    static let solveImageUnreadable = tr("That file is not a picture.", "这个文件不是图片。", "このファイルは画像ではありません。")
    static let solveCameraUnavailable = tr("No camera was found.", "没有找到摄像头。", "カメラが見つかりません。")
    static let solveCameraNotAuthorized = tr("Camera access is not allowed. Allow it in System Settings › Privacy & Security › Camera.",
                                             "没有摄像头权限。请在系统设置 › 隐私与安全性 › 摄像头里允许。",
                                             "カメラへのアクセスが許可されていません。システム設定 › プライバシーとセキュリティ › カメラで許可してください。")
    static let solveCameraFailed = tr("The camera could not start.", "摄像头没能启动。", "カメラを起動できませんでした。")
    static let solvePhotoFailed = tr("The camera did not give a picture.", "摄像头没有给出照片。", "カメラから写真を取得できませんでした。")
    static let toolsAsk = tr("Tools ask", "工具使用", "ツールが使うサービス")
    static let keyLabel = tr("Key", "密钥", "キー")
    static let modelLabel = tr("Model", "模型", "モデル")
    static let keyPlaceholder = tr("Paste the API key and press Return", "粘贴 API 密钥，然后按回车", "API キーをペーストして Return")
    static let keyStored = tr("A key is stored in your keychain.", "密钥已存在你的钥匙串里。", "キーはキーチェーンに保存されています。")
    static let keyMissing = tr("No key yet.", "还没有密钥。", "キーはまだありません。")
    static let keyUnreadable = tr("The key could not be read from the keychain.", "无法从钥匙串读取密钥。", "キーチェーンからキーを読み出せませんでした。")
    static let removeKey = tr("Remove Key", "移除密钥", "キーを削除")
    static let checkKey = tr("Check", "检查", "確認")
    static let checking = tr("Asking the service…", "正在询问服务…", "サービスに問い合わせ中…")
    static let keyAccepted = tr("The service accepts the key.", "服务接受这个密钥。", "サービスがキーを受け付けました。")
    static let settingsNote = tr(
        "Keys are kept in your login keychain and go only to the service they belong to. What you send to a model travels from this Mac straight to that service.",
        "密钥存在你的登录钥匙串里，只会发给它所属的服务。你发给模型的内容从这台 Mac 直接送到那家服务。",
        "キーはログインキーチェーンに保存され、そのキーのサービスにだけ送られます。モデルに送る内容は、この Mac からそのサービスへ直接送られます。")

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
