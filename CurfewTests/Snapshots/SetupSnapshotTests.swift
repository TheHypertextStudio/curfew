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
            // The schedule a fresh install starts from.
            model.settings.schedule = CurfewSettings.default.schedule
            // Show the sign-in offer a fresh install sees.
            model.settings.accountSync.enrollment = nil
            let size = GettingStartedLayout.windowSize

            // Setup is drawn over its own sky, so it looks the same in light and dark.
            for (name, flow) in Self.setupFlows() {
                try renderHosted(
                    setupView(flow: flow).environment(model),
                    named: "setup-\(name)", width: size.width, height: size.height,
                    settlingTime: 0.3, scale: 2, to: directory
                )
            }
            try renderSetupFloatingSurfaces(model: model, to: directory)
            try renderSetupVariants(to: directory)
        }

        /// The screens in a state the walk through setup doesn't show.
        private func renderSetupVariants(to directory: URL) throws {
            func render(_ name: String, _ flow: FirstRunFlow, _ model: CurfewAppModel) throws {
                let size = GettingStartedLayout.windowSize
                try renderHosted(
                    setupView(flow: flow).environment(model),
                    named: "setup-\(name)", width: size.width, height: size.height,
                    settlingTime: 0.3, scale: 2, to: directory
                )
            }
            func freshModel() -> CurfewAppModel {
                let model = Self.demoModel()
                model.settings.hasCompletedInitialSetup = false
                model.settings.schedule = CurfewSettings.default.schedule
                return model
            }

            var flow = FirstRunFlow()
            flow.leaveAccount()
            let weekends = freshModel()
            weekends.settings.schedule = weekends.setupScheduleDraft.with(pattern: .weekendsDiffer)
                .schedule(basedOn: weekends.settings.schedule)
            try render("2-schedule-weekends", flow, weekends)

            // The longest set of questions, whose buttons have to fit too.
            flow.chooseSchedule(.weeklySchedule)
            let work = freshModel()
            let preset = try XCTUnwrap(ReflectionPreset.evening.first { $0.id == "work" })
            // Set on the model alone, so nothing is saved.
            work.reflectionState.configuration = preset.applied(
                to: work.reflectionConfiguration, gate: .evening
            )
            try render("3-reflection-work", flow, work)

            // The demo Mac has already allowed Accessibility. This is before.
            flow.advance()
            let asked = freshModel()
            asked.isAccessibilityTrusted = false
            try render("4-permission-asking", flow, asked)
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
                scale: 2,
                to: directory
            )

            let preview = model.lockPreviewContent(now: model.currentTime, usesWeeklySchedule: true)
            try renderHosted(
                GettingStartedLockPreviewView(
                    content: preview,
                    model: model,
                    onEnd: {}
                ),
                named: "setup-lock-preview",
                width: 1280,
                height: 800,
                settlingTime: 0.3,
                scale: 2,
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
            add("schedule")
            flow.chooseSchedule(.weeklySchedule)
            add("reflection")
            flow.advance()
            add("permission")
            flow.updateAccessibilityGranted(true)
            flow.markCommitted()
            add("warnings")
            for name in ["background", "integrations", "ready"] {
                flow.advance()
                add(name)
            }
            return flows
        }
    }
#endif
