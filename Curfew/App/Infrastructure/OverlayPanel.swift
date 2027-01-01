import AppKit

/// Floating borderless `NSPanel` host shared by warning, lockout, and daybreak
/// overlays so WindowServer renders them across native full-screen Spaces and
/// never clamps them below the menu bar or display notch.
@MainActor
final class OverlayPanel: NSPanel {
    /// Whether this window's text field should have the keyboard.
    let input = CoveringInput()
    /// Leaves the morning screen while Escape is held; nil on other windows.
    var escapeHold: EscapeHold?
    /// Counts what this window receives while a gate shows.
    var inputLog: CoveringInputLog?

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        true
    }

    /// Escape is read here, ahead of SwiftUI, so leaving never depends on a
    /// view that may have stopped responding.
    override func sendEvent(_ event: NSEvent) {
        logInput(event)
        // Escape first cancels text an input method is still composing.
        let isComposing = (firstResponder as? NSTextView)?.hasMarkedText() ?? false
        if !isComposing, escapeHold?.handle(event) == true {
            return
        }
        super.sendEvent(event)
    }

    /// AppKit selects a field's whole text when it takes focus, so after the
    /// keyboard returns the next key would erase a half-typed answer. The
    /// cursor goes to the end instead.
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let accepted = super.makeFirstResponder(responder)
        guard accepted else { return false }
        if let editor = (responder as? NSTextField)?.currentEditor() {
            editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
        } else if let textView = responder as? NSTextView {
            let length = (textView.string as NSString).length
            if textView.selectedRange().length == length, length > 0 {
                textView.setSelectedRange(NSRange(location: length, length: 0))
            }
        }
        return true
    }

    private func logInput(_ event: NSEvent) {
        guard let inputLog, let contentView else { return }
        if event.type == .keyDown, !event.isARepeat {
            inputLog.keyPressed()
        } else if event.type == .leftMouseDown {
            var point = contentView.convert(event.locationInWindow, from: nil)
            if !contentView.isFlipped {
                point.y = contentView.bounds.height - point.y
            }
            inputLog.clicked(onControl: input.hasControl(at: point))
        }
    }

    override func resignKey() {
        escapeHold?.cancel()
        super.resignKey()
    }

    /// AppKit clamps ordinary borderless windows below the menu bar and notch;
    /// full-screen overlays must keep the full display frame unchanged.
    override func constrainFrameRect(_ frameRect: NSRect, to _: NSScreen?) -> NSRect {
        frameRect
    }

    static func make(
        frame: NSRect,
        configuration: OverlayWindowConfiguration,
        screen: NSScreen? = nil
    ) -> OverlayPanel {
        let panel = OverlayPanel(
            contentRect: frame,
            styleMask: configuration.styleMask,
            backing: .buffered,
            defer: false,
            screen: screen
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = configuration.ignoresMouseEvents
        // Otherwise macOS drops this window's keys and clicks, Escape
        // included, for as long as Curfew has a dialog such as an alert open.
        panel.worksWhenModal = !configuration.ignoresMouseEvents
        return panel
    }
}
