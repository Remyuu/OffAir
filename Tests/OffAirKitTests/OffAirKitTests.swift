import AppKit
import Foundation
import OffAirKit
import Testing

@MainActor
private final class PlainTool: OffAirTool {
    static let manifest = ToolManifest(id: "plain", name: ["en": "Plain"], symbol: "square")
    init(context: ToolContext) {}
    func makeView() -> NSView { NSView() }
}

@MainActor
private final class OtherTool: OffAirTool {
    static let manifest = ToolManifest(id: "other", name: ["en": "Other"], symbol: "circle")
    init(context: ToolContext) {}
    func makeView() -> NSView { NSView() }
}

/// Asks for a macOS that does not exist yet.
@MainActor
private final class FutureTool: OffAirTool {
    static let manifest = ToolManifest(id: "future", name: ["en": "Future"], symbol: "clock",
                                       minimumOS: OperatingSystemVersion(majorVersion: 999, minorVersion: 0, patchVersion: 0))
    init(context: ToolContext) {}
    func makeView() -> NSView { NSView() }
}

private func manifest(_ id: String = "tool", name: [String: String] = ["en": "Tool"],
                      surface: ToolManifest.Surface = .hidden, needs: Set<ToolManifest.Capability> = []) -> ToolManifest {
    ToolManifest(id: id, name: name, symbol: "square", surface: surface, needs: needs)
}

@Test func identifiersAreLowercaseWordsWithHyphens() throws {
    try ToolRegistry.validate(manifest("note"))
    try ToolRegistry.validate(manifest("live-captions"))
    try ToolRegistry.validate(manifest("ocr2"))
    for bad in ["", "Note", "2fast", "-x", "screen translate", "笔记", "a_b"] {
        #expect(throws: ToolRegistry.RegistrationError.invalidIdentifier(bad)) { try ToolRegistry.validate(manifest(bad)) }
    }
    #expect(throws: ToolRegistry.RegistrationError.missingName("tool")) { try ToolRegistry.validate(manifest(name: [:])) }
    #expect(throws: ToolRegistry.RegistrationError.missingName("tool")) { try ToolRegistry.validate(manifest(name: ["en": ""])) }
}

@Test func aToolThatCapturesAndAnswersCannotBeHidden() throws {
    // Capturing alone, answering alone, and transcribing or translating what is captured may all stay hidden.
    try ToolRegistry.validate(manifest(needs: [.screenCapture]))
    try ToolRegistry.validate(manifest(needs: [.aiAnswer, .network]))
    try ToolRegistry.validate(manifest(needs: [.systemAudio, .aiTranslate, .network]))
    try ToolRegistry.validate(manifest(needs: [.screenCapture, .aiTranslate]))

    // Capturing and letting a model answer freely has to be seen by everyone who watches the screen.
    for capture in ToolManifest.Capability.capturing {
        #expect(throws: ToolRegistry.RegistrationError.mustBeShared("tool")) {
            try ToolRegistry.validate(manifest(needs: [capture, .aiAnswer]))
        }
        try ToolRegistry.validate(manifest(surface: .shared, needs: [capture, .aiAnswer]))
    }
}

@MainActor
@Test func registryKeepsToolsInOrderAndRefusesDuplicates() throws {
    let registry = ToolRegistry()
    try registry.register(PlainTool.self)
    try registry.register(OtherTool.self)
    try registry.register(FutureTool.self)
    #expect(registry.tools.map { $0.manifest.id } == ["plain", "other", "future"])
    #expect(registry.available.map { $0.manifest.id } == ["plain", "other"], "a tool that needs a newer macOS is left out")
    #expect(registry.tool(id: "other") != nil)
    #expect(registry.tool(id: "missing") == nil)
    #expect(throws: ToolRegistry.RegistrationError.duplicateIdentifier("plain")) { try registry.register(PlainTool.self) }
    #expect(registry.tools.count == 3)
}

@Test func namesFollowTheLanguage() {
    let name = ["en": "Note", "zh-Hans": "笔记", "ja": "メモ"]
    #expect(ToolManifest.localized(name, languages: ["zh-Hans-CN", "en-US"]) == "笔记")
    #expect(ToolManifest.localized(name, languages: ["ja-JP"]) == "メモ")
    #expect(ToolManifest.localized(name, languages: ["en-GB"]) == "Note")
    #expect(ToolManifest.localized(name, languages: ["fr-FR"]) == "Note", "English when nothing fits")
    #expect(ToolManifest.localized(["zh-Hans": "笔记"], languages: ["fr-FR"]) == "笔记", "whatever there is when there is no English")
    #expect(ToolManifest.localized([:], languages: ["en"]) == nil)
    #expect(manifest("some-tool", name: ["en": "Some Tool"]).localizedName == "Some Tool")
}

@Test func settingsAreKeptUnderTheToolsIdentifier() throws {
    let suite = "offair.tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let settings = ToolSettings(toolID: "note", defaults: defaults)
    #expect(settings.key("fontSize") == "tool.note.fontSize")
    #expect(settings.string("language") == nil)
    #expect(settings.bool("wraps", default: true))
    settings.set("ja", for: "language")
    settings.set(false, for: "wraps")
    settings.set(15.5, for: "fontSize")
    #expect(settings.string("language") == "ja")
    #expect(!settings.bool("wraps", default: true))
    #expect(settings.double("fontSize") == 15.5)
    #expect(defaults.string(forKey: "tool.note.language") == "ja")

    // Another tool does not see them.
    #expect(ToolSettings(toolID: "web", defaults: defaults).string("language") == nil)

    settings.set(nil, for: "language")
    #expect(settings.string("language") == nil)
}

// The keychain itself. Off unless OFFAIR_KEYCHAIN_TEST is set: it writes an entry of its own into the
// login keychain and removes it again, and a locked keychain asks for its password.
@Test(.enabled(if: ProcessInfo.processInfo.environment["OFFAIR_KEYCHAIN_TEST"] != nil))
func keychainKeepsAndForgetsASecret() throws {
    let store = KeychainStore(service: "offair-tests-" + UUID().uuidString)
    #expect(try store.secret(for: "key") == nil)
    try store.setSecret("first", for: "key")
    #expect(try store.secret(for: "key") == "first")
    try store.setSecret("second 世界", for: "key")
    #expect(try store.secret(for: "key") == "second 世界")
    #expect(try store.secret(for: "another") == nil)
    try store.setSecret(nil, for: "key")
    #expect(try store.secret(for: "key") == nil)
    try store.setSecret("", for: "key")
    try store.setSecret(nil, for: "never stored")
}
