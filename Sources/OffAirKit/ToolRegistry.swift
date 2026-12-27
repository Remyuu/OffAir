import Foundation

/// The tools a host offers, in the order they were registered.
@MainActor
public final class ToolRegistry {
    /// The registry the app reads. Register a tool here before the app starts.
    public static let shared = ToolRegistry()

    public enum RegistrationError: Error, Equatable, CustomStringConvertible {
        /// The identifier is not lowercase letters, digits and hyphens, starting with a letter.
        case invalidIdentifier(String)
        /// Another tool is registered under the identifier.
        case duplicateIdentifier(String)
        /// The manifest has no name.
        case missingName(String)

        public var description: String {
            switch self {
            case .invalidIdentifier(let id):
                return "\"\(id)\" is not a tool identifier: use lowercase letters, digits and hyphens, starting with a letter"
            case .duplicateIdentifier(let id):
                return "a tool is already registered as \"\(id)\""
            case .missingName(let id):
                return "the tool \"\(id)\" has no name"
            }
        }
    }

    /// Every registered tool, also those that need a newer macOS than this Mac runs.
    public private(set) var tools: [OffAirTool.Type] = []

    public init() {}

    /// Optional tools disabled by the host. Their manifests remain available to its catalog.
    public var disabled: Set<String> = []

    /// The enabled tools that run on this Mac.
    public var available: [OffAirTool.Type] { tools.filter { $0.manifest.isAvailable && !disabled.contains($0.manifest.id) } }

    public func tool(id: String) -> OffAirTool.Type? { tools.first { $0.manifest.id == id } }

    /// Adds a tool. Throws when the manifest breaks a rule, and adds nothing then.
    public func register(_ tool: OffAirTool.Type) throws {
        let manifest = tool.manifest
        try ToolRegistry.validate(manifest)
        guard self.tool(id: manifest.id) == nil else { throw RegistrationError.duplicateIdentifier(manifest.id) }
        tools.append(tool)
    }

    /// Check identity and naming. Window protection belongs to the host for every capability.
    public nonisolated static func validate(_ manifest: ToolManifest) throws {
        let id = manifest.id
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        guard let first = id.unicodeScalars.first, CharacterSet.lowercaseLetters.contains(first), first.isASCII,
              id.unicodeScalars.allSatisfy(allowed.contains) else {
            throw RegistrationError.invalidIdentifier(id)
        }
        guard manifest.name.values.contains(where: { !$0.isEmpty }) else { throw RegistrationError.missingName(id) }
    }
}
