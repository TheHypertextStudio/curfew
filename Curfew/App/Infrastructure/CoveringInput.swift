import Observation
import SwiftUI

/// Tells one covering window's view when typing must land in its text field.
///
/// Every Space and display has its own covering window, and each draws the
/// same question with its own field. SwiftUI takes focus from one window's
/// field when another window's field asks for it, and never gives it back, so
/// after a Space switch the keyboard could belong to a window whose field
/// ignored every key. The stage therefore names the one window that has the
/// keyboard, and asks its view to focus the field again whenever the keyboard
/// comes back to it.
@Observable
@MainActor
final class CoveringInput {
    /// Whether this window's field may ask for focus on its own.
    private(set) var takesKeyboard = true
    /// Bumped each time the field must take focus again.
    private(set) var focusRequests = 0
    /// Where this window's controls are, from its top left corner. AppKit sees
    /// one view behind a SwiftUI button and the empty sky alike, so the
    /// controls say where they are for the input log.
    @ObservationIgnored private var controlFrames: [UUID: CGRect] = [:]

    func hasControl(at point: CGPoint) -> Bool {
        controlFrames.values.contains { $0.contains(point) }
    }

    func setControlFrame(_ frame: CGRect?, for id: UUID) {
        controlFrames[id] = frame
    }

    /// The keyboard went to another covering window.
    func yieldKeyboard() {
        takesKeyboard = false
    }

    /// The keyboard is this window's. `isTyping` is true while a text field
    /// already has it, which must not be disturbed.
    func takeKeyboard(isTyping: Bool) {
        takesKeyboard = true
        if !isTyping {
            focusRequests += 1
        }
    }
}

extension EnvironmentValues {
    /// The input state of the covering window this view is in. Nil in ordinary
    /// windows and previews, where a field manages its own focus.
    @Entry var coveringInput: CoveringInput?
}

extension View {
    /// Runs `focus` each time the covering window needs its field focused again.
    func onKeyboardReturn(_ focus: @escaping @MainActor () async -> Void) -> some View {
        modifier(KeyboardReturnModifier(focus: focus))
    }
}

extension View {
    /// Marks a control, or a row of them, for the input log.
    func coveringControl() -> some View {
        modifier(CoveringControlModifier())
    }
}

private struct CoveringControlModifier: ViewModifier {
    @Environment(\.coveringInput) private var input
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                input?.setControlFrame($0, for: id)
            }
            .onDisappear { input?.setControlFrame(nil, for: id) }
    }
}

private struct KeyboardReturnModifier: ViewModifier {
    @Environment(\.coveringInput) private var input
    let focus: @MainActor () async -> Void

    func body(content: Content) -> some View {
        content.onChange(of: input?.focusRequests ?? 0) {
            Task { await focus() }
        }
    }
}
