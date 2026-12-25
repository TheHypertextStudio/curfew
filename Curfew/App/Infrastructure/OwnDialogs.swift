import AppKit
import os

/// Curfew's own dialogs that make the rest of the app wait, such as the
/// updater's "You're up to date" or a file picker.
///
/// While one is open, macOS drops every key and click meant for Curfew's other
/// windows. A covering screen hides the dialog, so a person could neither use
/// the screen nor find what blocks it.
@MainActor
enum OwnDialogs {
    /// Closes the open dialog as if it was cancelled. A dialog opened from
    /// another one closes first; the next stage check closes the one under it.
    static func close() {
        guard let dialog = NSApp.modalWindow else { return }
        stageLogger.notice("Closing a dialog of Curfew's own under a covering screen")
        if let picker = dialog as? NSSavePanel {
            picker.cancel(nil)
            return
        }
        NSApp.stopModal(withCode: .abort)
        // The dialog's loop notices the stop only after its next event.
        if let wake = NSEvent.otherEvent(
            with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0
        ) {
            NSApp.postEvent(wake, atStart: true)
        }
    }
}
