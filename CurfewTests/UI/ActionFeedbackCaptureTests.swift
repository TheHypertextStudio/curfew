import AppKit
@testable import Curfew
import Foundation
import SwiftUI
import Testing

/// Shows a Settings row with the button on screen through one press, so a
/// capture can show the label, the done state and the reset. Without
/// CURFEW_CAPTURE_DIR it only checks that the press resets.
@MainActor
struct ActionFeedbackCaptureTests {
    @Test func aCopyRowConfirmsThenResets() async throws {
        let directory = ProcessInfo.processInfo.environment["CURFEW_CAPTURE_DIR"]
        // A capture needs the done state held longer than a screen grab takes
        // on a loaded machine; the real delay is checked in ActionFeedbackTests.
        let hold: Duration = directory == nil ? .milliseconds(500) : .seconds(8)
        let feedback = ActionFeedback(
            doneTitle: "Copied", wait: { try? await Task.sleep(for: hold) }, announce: { _ in }
        )
        let window = NSWindow(
            contentRect: CGRect(x: 300, y: 300, width: 560, height: 150),
            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: SettingsGroup("Manual setup") {
                SettingsRow(
                    title: "Assistant configuration",
                    detail: "Add the bundled curfew-mcp server to your assistant's MCP configuration."
                ) {
                    ActionFeedbackButton(
                        "Copy configuration", feedback: feedback,
                        style: CurfewSecondaryButtonStyle(size: SettingsActionRow.buttonSize)
                    ) {}
                }
            }
            .padding(24)
            .frame(width: 560, height: 150)
        )
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        try await mark("1-idle", window: window, in: directory)
        let press = Task { await feedback.run {} }
        try await Task.sleep(for: .milliseconds(300))
        #expect(feedback.phase == .done)
        try await mark("2-done", window: window, in: directory)
        await press.value
        #expect(feedback.phase == .idle)
        try await mark("3-reset", window: window, in: directory)
    }

    private func mark(_ name: String, window: NSWindow, in directory: String?) async throws {
        guard let directory else { return }
        try String(window.windowNumber).write(
            toFile: "\(directory)/\(name)", atomically: true, encoding: .utf8
        )
        try await Task.sleep(for: .seconds(4))
    }
}
