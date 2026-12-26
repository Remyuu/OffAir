import AppKit
import SwiftUI

public extension View {
    /// Takes the window that shows this view out of screen sharing.
    ///
    /// ```swift
    /// WindowGroup {
    ///     SecretsView()
    ///         .hiddenFromScreenSharing()
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - hidden: Pass `false` to leave the window shareable. Switching from `false` back to `true`
    ///     on a window that was already hidden once does not take effect on every macOS version;
    ///     `onVerify` tells you the real state. Use ``OffAirWindow`` when you need a reliable toggle.
    ///   - onVerify: Called with what the window server reports after each change: `true` when the
    ///     window is confirmed hidden.
    func hiddenFromScreenSharing(_ hidden: Bool = true, onVerify: ((Bool) -> Void)? = nil) -> some View {
        background(WindowSharingSetter(hidden: hidden, onVerify: onVerify))
    }
}

private struct WindowSharingSetter: NSViewRepresentable {
    let hidden: Bool
    let onVerify: ((Bool) -> Void)?

    func makeNSView(context: Context) -> SetterView {
        let v = SetterView()
        v.wantsHidden = hidden
        v.onVerify = onVerify
        return v
    }

    func updateNSView(_ view: SetterView, context: Context) {
        view.onVerify = onVerify
        if view.wantsHidden != hidden {
            view.wantsHidden = hidden
            view.apply()
        }
    }

    final class SetterView: NSView {
        var wantsHidden = true
        var onVerify: ((Bool) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let window else { return }
            window.sharingType = wantsHidden ? .none : .readOnly
            onVerify?(window.isHiddenFromScreenSharing)
        }
    }
}
