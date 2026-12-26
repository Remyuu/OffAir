import AppKit

let command: Command
do {
    command = try CommandLineParser.parse(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("offair: \(error)\n\n\(usage)".utf8))
    exit(2)
}

// Top-level code runs on the main thread; say so, because everything that touches AppKit is main-actor only.
MainActor.assumeIsolated {
    switch command {
    case .help:
        print(usage, terminator: "")
    case .version:
        print(offairVersion)
    case .doctor(let json):
        exit(Doctor.run(json: json))
    case .app, .show:
        var show: ShowOptions?
        if case .show(let options) = command { show = options }
        let app = NSApplication.shared
        let delegate = AppDelegate(show: show)
        app.delegate = delegate
        // No Dock icon and no menu bar of its own: the top-left corner keeps showing the app you are working in.
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
