import AppKit
@testable import Curfew
import CurfewKit
import Foundation
import SwiftUI
import Testing

@MainActor
struct WorkBlockBlockedViewTests {
    private func state(reason: String = "") -> WorkBlockBlockedState {
        let state = WorkBlockBlockedState()
        state.appName = "Messages"
        state.appIcon = NSWorkspace.shared.icon(forFile: "/System/Applications/Messages.app")
        state.blockTitle = "Complete LVBT social strategy"
        state.reason = reason
        return state
    }

    @Test func addingNeedsAReasonOfTenCharacters() {
        #expect(!state(reason: "for work").reasonIsLongEnough)
        #expect(state(reason: "Reply to the client about the deck").reasonIsLongEnough)
    }

    /// Shows the real panel over the desktop for a capture when
    /// CURFEW_CAPTURE_DIR is set; it checks the panel's size either way.
    @Test func theNoticeShowsOverTheDesktop() async throws {
        let store = WorkBlockStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("blocked-\(UUID().uuidString)", isDirectory: true)
        )
        let coordinator = WorkBlockCoordinator(store: store)
        coordinator.startManualBlock(
            profile: WorkBlockProfile(name: "Complete LVBT social strategy"), minutes: 50,
            at: Date()
        )
        let panel = WorkBlockBlockedPanel(coordinator: coordinator)
        panel.show(bundleID: "com.apple.MobileSMS")
        panel.state.reason = "Reply to the client about the deck"
        defer { panel.close() }
        let window = try #require(panel.window)
        #expect(window.frame.width == WorkBlockBlockedView.width)
        guard let directory = ProcessInfo.processInfo.environment["CURFEW_CAPTURE_DIR"]
        else { return }
        // The test host may not record the screen, so it hands the window
        // to whoever set the directory and holds the panel up meanwhile.
        try String(window.windowNumber).write(
            toFile: directory + "/window-id", atomically: true, encoding: .utf8
        )
        try await Task.sleep(for: .seconds(8))
    }

    @Test(arguments: [
        ("com.apple.Safari", WorkBlockBlockedKind.otherBrowser, "safari"),
        ("com.google.Chrome", WorkBlockBlockedKind.chromeProfile, "chrome-profile")
    ])
    func browserNoticesOfferNoReason(
        bundleID: String,
        kind: WorkBlockBlockedKind,
        name: String
    ) async throws {
        let store = WorkBlockStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("blocked-\(UUID().uuidString)", isDirectory: true)
        )
        let coordinator = WorkBlockCoordinator(store: store)
        coordinator.startManualBlock(
            profile: WorkBlockProfile(name: "Complete LVBT social strategy"), minutes: 50,
            at: Date()
        )
        let panel = WorkBlockBlockedPanel(coordinator: coordinator)
        panel.show(bundleID: bundleID, kind: kind)
        defer { panel.close() }
        #expect(panel.state.reasonPrompt == nil)
        #expect(panel.state.explanation != nil)
        let window = try #require(panel.window)
        guard let directory = ProcessInfo.processInfo.environment["CURFEW_CAPTURE_DIR"]
        else { return }
        try String(window.windowNumber).write(
            toFile: directory + "/window-id-" + name, atomically: true, encoding: .utf8
        )
        try await Task.sleep(for: .seconds(6))
    }
}
