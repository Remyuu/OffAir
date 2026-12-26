import Foundation

/// A tool's own settings, kept in the app's defaults under the tool's identifier.
///
/// Not a place for secrets. Keys for a service belong in the keychain.
public struct ToolSettings {
    public let toolID: String
    private let defaults: UserDefaults

    public init(toolID: String, defaults: UserDefaults = .standard) {
        self.toolID = toolID
        self.defaults = defaults
    }

    /// The name a setting is stored under: `tool.<identifier>.<name>`.
    public func key(_ name: String) -> String { "tool.\(toolID).\(name)" }

    public func string(_ name: String) -> String? { defaults.string(forKey: key(name)) }

    public func bool(_ name: String, default fallback: Bool = false) -> Bool {
        defaults.object(forKey: key(name)) as? Bool ?? fallback
    }

    public func double(_ name: String) -> Double? { defaults.object(forKey: key(name)) as? Double }

    /// Stores a string, a number, a boolean, a date, data, or an array or dictionary of those. `nil` removes the setting.
    public func set(_ value: Any?, for name: String) {
        if let value {
            defaults.set(value, forKey: key(name))
        } else {
            defaults.removeObject(forKey: key(name))
        }
    }
}
