import AppKit
import SwiftUI

/// Puts the cursor in the text field it sits behind, as a click would.
///
/// SwiftUI's own focus request had no effect on Today's editor, which appears
/// at the moment it asks: the field looked ready, but typing went nowhere. This
/// asks the window directly, and asks again for a moment because the field can
/// arrive after this view does.
struct FieldCursor: NSViewRepresentable {
    func makeNSView(context _: Context) -> CursorView {
        let view = CursorView()
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_: CursorView, context _: Context) {}

    final class CursorView: NSView {
        private static let attempts = 20
        private static let pause = Duration.milliseconds(50)
        private var request: Task<Void, Never>?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            request?.cancel()
            guard window != nil else { return }
            request = Task { [weak self] in
                for _ in 0 ..< Self.attempts {
                    guard !Task.isCancelled, let self, !takeCursor() else { return }
                    try? await Task.sleep(for: Self.pause)
                }
            }
        }

        /// Whether the field has the cursor now.
        private func takeCursor() -> Bool {
            guard let window, let root = window.contentView else { return true }
            if window.firstResponder is NSTextView {
                return true
            }
            let area = convert(bounds, to: nil)
            guard let field = Self.field(in: root, touching: area),
                  window.makeFirstResponder(field) else { return false }
            // A field selects all its text, so the first key would replace it.
            if let editor = window.firstResponder as? NSTextView {
                editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            }
            return true
        }

        private static func field(in view: NSView, touching area: NSRect) -> NSView? {
            let isEditable = (view as? NSTextField)?.isEditable
                ?? (view as? NSTextView)?.isEditable ?? false
            if isEditable, !view.isHiddenOrHasHiddenAncestor,
               view.convert(view.bounds, to: nil).intersects(area) {
                return view
            }
            for child in view.subviews {
                if let found = field(in: child, touching: area) {
                    return found
                }
            }
            return nil
        }
    }
}
