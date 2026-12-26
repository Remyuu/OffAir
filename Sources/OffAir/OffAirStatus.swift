import Foundation

/// The verified protection state of an ``OffAirWindow``.
public struct OffAirStatus: Equatable, Sendable {
    public enum Problem: Equatable, Sendable {
        /// Protection was requested, but the window server still treats the window as shareable.
        case notApplied(reported: WindowSharingState?)
        /// Other on-screen windows of this app (menus, dialogs, popovers) are shareable.
        /// Reported only while ``OffAirGuard`` is running.
        case auxiliaryWindowsExposed(count: Int)
    }

    public enum Level: Sendable, Equatable {
        /// Protection is on and the window server confirms it.
        case hidden
        /// Protection is off: the window shows up in screen sharing like any other.
        case visible
        /// Protection is on but something is wrong. See ``OffAirStatus/problems``.
        case failing
    }

    /// Whether protection was asked for.
    public let isRequested: Bool
    /// What stops the protection from holding. Empty when everything checks out.
    public let problems: [Problem]

    public init(isRequested: Bool, problems: [Problem] = []) {
        self.isRequested = isRequested
        self.problems = problems
    }

    public var level: Level {
        guard isRequested else { return .visible }
        return problems.isEmpty ? .hidden : .failing
    }

    /// `true` when protection is on and verified.
    public var isHidden: Bool { level == .hidden }
}
