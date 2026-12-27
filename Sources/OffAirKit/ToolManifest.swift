import AppKit

/// What a tool is and what it needs. A host reads it before the tool is created.
public struct ToolManifest {
    /// Where a tool fits. All tools start protected from screen sharing.
    public enum Surface: String, Sendable {
        /// In the island or in a window.
        case hidden
        /// In a separate protected window, for tools that need more room.
        case windowOnly

        /// Older tools used this spelling for a standalone window.
        @available(*, deprecated, renamed: "windowOnly")
        public static var shared: Self { .windowOnly }
    }

    /// What a tool uses beyond its own view.
    public enum Capability: String, Hashable, Sendable, CaseIterable {
        /// Records what the Mac plays.
        case systemAudio
        /// Uses microphone input after permission.
        case microphone
        /// Takes pictures of the screen.
        case screenCapture
        /// Uses the camera.
        case camera
        /// Lets a model answer freely about what it is given.
        case aiAnswer
        /// Lets a model transcribe or translate what it is given, and nothing more.
        case aiTranslate
        /// Talks to the network.
        case network

        /// The capabilities that take in what is on the screen, in the speakers or in front of the camera.
        public static let capturing: Set<Capability> = [.systemAudio, .microphone, .screenCapture, .camera]
    }

    /// How large a window of the tool is.
    public struct WindowLayout: Sendable {
        public var defaultSize: NSSize
        public var minimumSize: NSSize

        public init(defaultSize: NSSize = NSSize(width: 480, height: 360), minimumSize: NSSize = NSSize(width: 380, height: 220)) {
            self.defaultSize = defaultSize
            self.minimumSize = minimumSize
        }
    }

    /// Lowercase letters, digits and hyphens, starting with a letter: `"live-captions"`. Never shown to the user.
    public var id: String
    /// The name by language: `["en": "Note", "zh-Hans": "笔记", "ja": "メモ"]`.
    public var name: [String: String]
    /// The name of a system symbol.
    public var symbol: String
    public var surface: Surface
    public var needs: Set<Capability>
    /// The oldest macOS the tool runs on. A host leaves the tool out on anything older.
    public var minimumOS: OperatingSystemVersion
    public var window: WindowLayout

    public init(id: String,
                name: [String: String],
                symbol: String,
                surface: Surface = .hidden,
                needs: Set<Capability> = [],
                minimumOS: OperatingSystemVersion = OperatingSystemVersion(majorVersion: 13, minorVersion: 0, patchVersion: 0),
                window: WindowLayout = WindowLayout()) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.surface = surface
        self.needs = needs
        self.minimumOS = minimumOS
        self.window = window
    }

    /// The name in the user's language.
    public var localizedName: String { ToolManifest.localized(name) ?? id }

    /// Whether the tool runs on this Mac's system.
    public var isAvailable: Bool { ProcessInfo.processInfo.isOperatingSystemAtLeast(minimumOS) }

    /// Picks the entry of a table of strings by language that fits the user best.
    ///
    /// The system's order of languages decides; `OFFAIR_LANG` overrides it, as it does for the app's own strings.
    /// English is the fallback. Tools can use this for their own strings.
    /// - Parameter languages: The languages to go by, best first. Leave out to use the user's.
    public static func localized(_ table: [String: String], languages: [String]? = nil) -> String? {
        guard !table.isEmpty else { return nil }
        var preferred = languages ?? Locale.preferredLanguages
        if languages == nil, let forced = ProcessInfo.processInfo.environment["OFFAIR_LANG"], !forced.isEmpty {
            preferred = [forced]
        }
        // English first: when nothing fits, the first of the offered languages is what comes back.
        let offered = (table["en"] != nil ? ["en"] : []) + table.keys.filter { $0 != "en" }.sorted()
        if let match = Bundle.preferredLocalizations(from: offered, forPreferences: preferred).first, let text = table[match] {
            return text
        }
        return table[offered[0]]
    }
}
