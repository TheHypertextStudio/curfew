#if DEBUG
    import AppKit
    @testable import Curfew
    import CurfewKit
    import SwiftUI
    import XCTest

    /// Setup screens for `just snapshot`: every screen, plus the floating drag
    /// panel and the lock preview.
    extension DestinationSnapshotTests {
        func testRenderSetupSteps() throws {
            let directory = try Self.snapshotsDirectory()
            let model = Self.demoModel()
            model.settings.hasCompletedInitialSetup = false
            // Show the sign-in offer a fresh install sees.
            model.settings.accountSync.enrollment = nil
            let size = GettingStartedLayout.windowSize

            // Setup is drawn over its own sky, so it looks the same in light and dark.
            for (name, flow) in Self.setupFlows() {
                try renderHosted(
                    setupView(flow: flow).environment(model),
                    named: "setup-\(name)", width: size.width, height: size.height,
                    settlingTime: 0.3, to: directory
                )
            }
            try renderSetupFloatingSurfaces(model: model, to: directory)
        }

        private func setupView(flow: FirstRunFlow) -> some View {
            GettingStartedView(
                flow: flow,
                notifications: FixedNotificationPermission(value: .notAsked),
                makeAccount: {
                    // Never the real Keychain: a fresh, signed-out account.
                    AccountEnrollmentController(
                        secretStore: EnrollmentRecoveryMemorySecretStore()
                    )
                }
            )
        }

        private func renderSetupFloatingSurfaces(
            model: CurfewAppModel,
            to directory: URL
        ) throws {
            let bundleURL = Bundle.main.bundleURL
            try renderHosted(
                GettingStartedDragPanelView(
                    icon: NSWorkspace.shared.icon(forFile: bundleURL.path),
                    bundleURL: bundleURL
                ),
                named: "setup-drag-panel",
                width: DragPanelPlacement.panelSize.width,
                height: DragPanelPlacement.panelSize.height,
                to: directory
            )

            let preview = model.lockPreviewContent(now: model.currentTime, usesWeeklySchedule: true)
            try renderHosted(
                GettingStartedLockPreviewView(
                    content: preview,
                    appearance: model.restAppearance,
                    onEnd: {}
                ),
                named: "setup-lock-preview",
                width: 1280,
                height: 800,
                settlingTime: 0.3,
                to: directory
            )
        }

        /// One fixed cursor per screen, in order.
        static func setupFlows() -> [(String, FirstRunFlow)] {
            var flows: [(String, FirstRunFlow)] = []
            var flow = FirstRunFlow()
            func add(_ name: String) {
                flows.append(("\(flows.count + 1)-\(name)", flow))
            }
            add("account")
            flow.leaveAccount()
            add("welcome")
            flow.begin()
            add("pitch")
            flow.advance()
            add("schedule")
            flow.chooseSchedule(.weeklySchedule)
            add("reflection")
            flow.advance()
            add("sunrise")
            flow.advance()
            add("permission")
            flow.updateAccessibilityGranted(true)
            flow.markCommitted(offersOptional: true)
            add("warnings")
            for name in ["optional", "integrations", "background", "ready"] {
                flow.advance()
                add(name)
            }
            return flows
        }
    }
#endif
