import AppKit
@testable import Curfew
import CurfewKit
import Foundation
import SwiftUI
import Testing

/// Puts the real Settings window on screen at the Work blocks page with a
/// running block, so a capture shows what the owner sees. Without
/// CURFEW_CAPTURE_DIR it only checks that the page lays out.
@MainActor
struct WorkBlocksSettingsCaptureTests {
    @Test func theWorkBlocksPageShowsARunningBlockAndItsProfiles() async throws {
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let model = CurfewAppModel(
            settingsStore: CurfewSettingsStore(defaults: defaults),
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            lockoutDeadlineStore: .ephemeralForTesting()
        )
        try addSampleBlock(to: model.workBlocks)

        let window = NSWindow(
            contentRect: CGRect(x: 200, y: 200, width: 860, height: 620),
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
                .frame(width: 860, height: 620)
        )
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        #expect(window.isVisible)
        guard let directory = ProcessInfo.processInfo.environment["CURFEW_CAPTURE_DIR"]
        else { return }
        try String(window.windowNumber).write(
            toFile: directory + "/window-id", atomically: true, encoding: .utf8
        )
        try await Task.sleep(for: .seconds(10))
    }

    private func addSampleBlock(to blocks: WorkBlockCoordinator) throws {
        let writing = try WorkBlockProfile(
            name: "LVBT",
            allowList: .init(
                applicationBundleIDs: ["com.apple.TextEdit", "com.figma.Desktop"],
                webScopes: [BrowserDestinationScope.validatedOrigin("https://docs.google.com")]
            ),
            isDefault: true
        )
        blocks.saveProfile(writing)
        try blocks.saveProfile(WorkBlockProfile(
            name: "Snorkel",
            allowList: .init(webScopes: [
                BrowserDestinationScope
                    .validatedOrigin("https://snorkel.ai")
            ])
        ))
        blocks.startManualBlock(profile: writing, minutes: 50, at: Date())
        blocks.setPasswordManager("com.1password.1password")
    }
}
