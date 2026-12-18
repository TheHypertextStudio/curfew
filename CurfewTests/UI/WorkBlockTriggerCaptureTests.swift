import AppKit
@testable import Curfew
import CurfewKit
import Foundation
import SwiftUI
import Testing

/// Shows the real Work blocks page while it answers `curfew-ctl block start`
/// from the inbox the command line writes, so a capture shows a terminal
/// command starting a block. Without CURFEW_CAPTURE_DIR it does nothing.
@MainActor
struct WorkBlockTriggerCaptureTests {
    @Test func aTerminalCommandStartsTheBlockShownInSettings() async throws {
        guard let directory = ProcessInfo.processInfo.environment["CURFEW_CAPTURE_DIR"],
              let cliStore = ProcessInfo.processInfo.environment["CURFEW_CAPTURE_CLI_STORE"]
        else { return }
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let model = CurfewAppModel(
            settingsStore: CurfewSettingsStore(defaults: defaults),
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            lockoutDeadlineStore: .ephemeralForTesting()
        )
        let snorkel = try WorkBlockProfile(
            name: "Snorkel",
            allowList: .init(
                applicationBundleIDs: ["com.microsoft.VSCode"],
                webScopes: [BrowserDestinationScope.validatedOrigin("https://snorkel.ai")]
            )
        )
        model.workBlocks.saveProfile(snorkel)
        let storeURL = URL(fileURLWithPath: cliStore, isDirectory: true)
        try WorkBlockStore(directory: storeURL).saveProfiles(model.workBlocks.profiles)
        let inbox = WorkBlockInbox(directory: storeURL.appendingPathComponent(
            "Inbox",
            isDirectory: true
        ))

        let window = NSWindow(
            contentRect: CGRect(x: 200, y: 200, width: 860, height: 560),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Work blocks"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: SettingsView(initialSection: .workBlocks)
                .environment(model)
                .curfewTheme(model)
                .frame(width: 860, height: 560)
        )
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        try String(window.windowNumber).write(
            toFile: directory + "/window-id", atomically: true, encoding: .utf8
        )
        for _ in 0 ..< 600 {
            model.workBlocks.drain(inbox, at: Date())
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}
