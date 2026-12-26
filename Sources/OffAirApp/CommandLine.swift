import AppKit

let offairVersion = "0.3.0"

let usage = """
OffAir \(offairVersion) — a place on your screen that you can see and your screen share cannot.

Usage:
  offair                     Open the island at the top of the screen.
  offair show [options] [-]  Show something from a script, in a hidden window or in the island.
  offair doctor [--json]     Check how this macOS handles the window setting.
  offair --version | --help

Options for show:
  -                     Read the text to show from standard input.
  --file PATH           Show a text, RTF or image file. Other files (PDF, HTML) open in a web view.
  --url URL             Show a web page.
  --follow              Keep reading standard input and append what arrives.
  --island              Use the island at the top of the screen instead of a window.
  --frame X,Y,W,H       Place the window, in points from the top-left of the main display.
  --on-top              Keep the window above other windows. With --island: keep the island open.
  --visible             Start without protection. The content then shows up in screen sharing.
  --read-only           Do not let the text be edited.
  --font-size N         Text size in points.
  --fail-closed         Blank the content whenever the protection cannot be confirmed.
  --appearance MODE     light or dark, for a window. Default: follow the system.
  --timeout SECONDS     Close after this long.
  --cycle SECONDS       With --island: open and close on a timer, to test recorders against the transition.
  --json                Report the verified state as JSON lines on standard output.

Text given on the command line would be visible in the process list, so there is no option
for it. Pipe it in instead:  pbpaste | offair show -

The window stays out of screen sharing that captures through ScreenCaptureKit. Recorders
that use the older capture interfaces still record it. See the README for what was tested.

"""

struct ShowOptions {
    var url: URL?
    var file: URL?
    var readsStandardInput = false
    var follow = false
    /// Top-left origin, in points, as given on the command line.
    var frame: NSRect?
    var keepOnTop = false
    var startVisible = false
    var readOnly = false
    var fontSize: CGFloat?
    var failClosed = false
    var appearance: NSAppearance.Name?
    var timeout: TimeInterval?
    var json = false
    /// Show the content in the island instead of a window.
    var island = false
    /// Seconds between opening and closing the island on a timer.
    var cycle: TimeInterval?
}

enum Command {
    case app
    case show(ShowOptions)
    case doctor(json: Bool)
    case help
    case version
}

struct UsageError: Error, CustomStringConvertible {
    let description: String
}

enum CommandLineParser {
    static func parse(_ arguments: [String]) throws -> Command {
        guard let first = arguments.first else { return .app }
        switch first {
        case "show": return .show(try parseShow(Array(arguments.dropFirst())))
        case "doctor":
            let rest = arguments.dropFirst()
            if let unknown = rest.first(where: { $0 != "--json" }) { throw UsageError(description: "unknown option for doctor: \(unknown)") }
            return .doctor(json: rest.contains("--json"))
        case "help", "--help", "-h": return .help
        case "version", "--version": return .version
        default:
            // Launch Services and debuggers pass arguments of their own; anything that is not a command opens the app.
            return .app
        }
    }

    private static func parseShow(_ arguments: [String]) throws -> ShowOptions {
        var options = ShowOptions()
        var index = 0

        func value(for option: String) throws -> String {
            index += 1
            guard index < arguments.count else { throw UsageError(description: "\(option) needs a value") }
            return arguments[index]
        }

        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "-": options.readsStandardInput = true
            case "--follow":
                options.follow = true
                options.readsStandardInput = true
            case "--file":
                let path = (try value(for: argument) as NSString).expandingTildeInPath
                guard FileManager.default.isReadableFile(atPath: path) else { throw UsageError(description: "cannot read \(path)") }
                options.file = URL(fileURLWithPath: path)
            case "--url":
                let text = try value(for: argument)
                guard let url = PaneController.url(fromUserInput: text) else { throw UsageError(description: "not a web address: \(text)") }
                options.url = url
            case "--frame":
                let parts = try value(for: argument).split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
                guard parts.count == 4, !parts.contains(nil), parts[2]! > 0, parts[3]! > 0 else { throw UsageError(description: "--frame wants X,Y,W,H") }
                options.frame = NSRect(x: parts[0]!, y: parts[1]!, width: parts[2]!, height: parts[3]!)
            case "--on-top": options.keepOnTop = true
            case "--visible": options.startVisible = true
            case "--read-only": options.readOnly = true
            case "--fail-closed": options.failClosed = true
            case "--json": options.json = true
            case "--island": options.island = true
            case "--cycle":
                guard let seconds = Double(try value(for: argument)), seconds >= 0.2 else { throw UsageError(description: "--cycle wants a number of seconds, 0.2 or more") }
                options.cycle = seconds
            case "--font-size":
                guard let size = Double(try value(for: argument)), size >= 6, size <= 400 else { throw UsageError(description: "--font-size wants a number between 6 and 400") }
                options.fontSize = CGFloat(size)
            case "--timeout":
                guard let seconds = Double(try value(for: argument)), seconds > 0 else { throw UsageError(description: "--timeout wants a number of seconds") }
                options.timeout = seconds
            case "--appearance":
                switch try value(for: argument) {
                case "light": options.appearance = .aqua
                case "dark": options.appearance = .darkAqua
                default: throw UsageError(description: "--appearance wants light or dark")
                }
            default:
                throw UsageError(description: "unknown option for show: \(argument)")
            }
            index += 1
        }
        let sources = [options.url != nil, options.file != nil, options.readsStandardInput].filter { $0 }.count
        if sources > 1 { throw UsageError(description: "give only one of --url, --file and standard input") }
        if options.island, options.frame != nil { throw UsageError(description: "--frame does not apply to --island") }
        if options.cycle != nil, !options.island { throw UsageError(description: "--cycle needs --island") }
        return options
    }
}
