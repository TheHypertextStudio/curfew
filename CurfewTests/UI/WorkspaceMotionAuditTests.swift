@testable import Curfew
import Foundation
import Testing

/// Regression guards enforcing `Documentation/motion-and-transitions.md`,
/// Reduce Motion gating, container stability, and duplicate-control removal
/// across Workspace, Setup, Settings, and Menu Bar surfaces.
@MainActor
struct WorkspaceMotionAuditTests {
    private static let auditedRelativePaths = [
        "Curfew/ContentView.swift",
        "Curfew/UI/Destinations/ScheduleView.swift",
        "Curfew/UI/DayRuleRow.swift",
        "Curfew/UI/Destinations/JournalPage.swift",
        "Curfew/UI/Destinations/JournalView.swift",
        "Curfew/UI/Destinations/JournalYearReviewView.swift",
        "Curfew/UI/Destinations/JournalStopChart.swift",
        "Curfew/UI/Destinations/JournalYearGridView.swift",
        "Curfew/UI/Destinations/ReflectionPromptsView.swift",
        "Curfew/UI/GettingStartedScaffold.swift",
        "Curfew/UI/GettingStartedView.swift",
        "Curfew/UI/GettingStartedStyle.swift",
        "Curfew/UI/Setup/SetupOpeningView.swift",
        "Curfew/UI/Setup/SetupAccountView.swift",
        "Curfew/UI/Setup/SetupScreens.swift",
        "Curfew/UI/Setup/SetupScheduleWeek.swift",
        "Curfew/UI/ActionFeedbackButton.swift",
        "Curfew/UI/MenuOneThingRow.swift",
        "Curfew/UI/CurfewMenuBarLabel.swift",
        "Curfew/UI/MenuStatusCard.swift",
        "Curfew/UI/EnforcementHealthBanner.swift",
        "Curfew/UI/CameraLiveIndicator.swift",
        "Curfew/UI/WorkBlocks/WorkBlockBlockedView.swift",
        "Curfew/UI/SettingsView.swift",
        "Curfew/UI/RestScreenSettingsView.swift",
        "Curfew/UI/RestAppearancePreview.swift",
        "Curfew/UI/RestAppearanceRows.swift",
        "Curfew/UI/RestScreenSaverSetupSection.swift",
        "Curfew/UI/SunriseSettingsView.swift",
        "Curfew/UI/Settings/SettingsPresencePanel.swift",
        "Curfew/UI/Settings/SettingsDevicesPanel.swift",
        "Curfew/UI/Settings/SettingsWorkBlocksPanel.swift",
        "Curfew/UI/CommitmentSettingsPanel.swift",
        "Curfew/UI/LicenseView.swift"
    ]

    private static var repoRoot: URL {
        var url = URL(fileURLWithPath: #filePath)
        url.deleteLastPathComponent() // UI/
        url.deleteLastPathComponent() // CurfewTests/
        url.deleteLastPathComponent() // repo root
        return url
    }

    @Test("Workspace, Setup, Settings, and Menu Bar gate animations and symbol effects")
    func workspaceSurfacesGateAnimationsAndSymbolEffects() throws {
        var violations: [String] = []
        for relative in Self.auditedRelativePaths {
            let url = Self.repoRoot.appendingPathComponent(relative)
            let content = try String(contentsOf: url, encoding: .utf8)
            let lines = content.components(separatedBy: .newlines)
            for (index, rawLine) in lines.enumerated() {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("//") || line.hasPrefix("///") {
                    continue
                }
                if line.contains("TimelineView(.animation(") {
                    continue
                }
                if line.contains(".animation(") || line.contains("withAnimation(") {
                    let windowEnd = min(lines.count, index + 4)
                    let snippet = lines[index ..< windowEnd].joined(separator: " ")
                    let allowed = snippet.contains("CurfewMotion.animation(")
                        || snippet.contains("reduceMotion ? nil")
                        || snippet.contains("animates ?")
                        || line.contains(".animation(nil")
                    if !allowed {
                        violations.append("\(relative):\(index + 1): \(line)")
                    }
                }
                if line.contains(".symbolEffect(.pulse") || line.contains(".symbolEffect(.wiggle"),
                   !line.contains("reduceMotion") {
                    violations.append("\(relative):\(index + 1): un-gated symbolEffect")
                }
            }
        }
        #expect(
            violations.isEmpty,
            "Un-gated workspace motion:\n\(violations.joined(separator: "\n"))"
        )
    }

    @Test("GettingStartedScaffold wraps keyed transitions in ZStack containers")
    func gettingStartedScaffoldUsesZStackForTransitions() throws {
        let url = Self.repoRoot.appendingPathComponent("Curfew/UI/GettingStartedScaffold.swift")
        let content = try String(contentsOf: url, encoding: .utf8)
        let zstackCount = content.components(separatedBy: "ZStack").count - 1
        #expect(zstackCount >= 3)
    }

    @Test("JournalPage does not duplicate the toolbar Edit prompts button")
    func journalPageHasNoDuplicateEditPromptsButton() throws {
        let url = Self.repoRoot.appendingPathComponent("Curfew/UI/Destinations/JournalPage.swift")
        let content = try String(contentsOf: url, encoding: .utf8)
        #expect(!content.contains("Button(\"Edit prompts\""))
    }

    @Test("SettingsPresencePanel has no duplicate Turn off row above the consent control")
    func settingsPresencePanelHasNoDuplicateTurnOffRow() throws {
        let url = Self.repoRoot
            .appendingPathComponent("Curfew/UI/Settings/SettingsPresencePanel.swift")
        let content = try String(contentsOf: url, encoding: .utf8)
        #expect(!content.contains("actionTitle: \"Turn off\""))
    }

    @Test("RestOwnWordsRow syncs external customLines changes")
    func restOwnWordsRowSyncsExternalCustomLines() throws {
        let url = Self.repoRoot.appendingPathComponent("Curfew/UI/RestAppearanceRows.swift")
        let content = try String(contentsOf: url, encoding: .utf8)
        #expect(content.contains(".onChange(of: model.restAppearance.customLines[line])"))
    }

    @Test("MenuStatusCard routes Presence settings and dismisses menu on health actions")
    func menuStatusCardRoutesPresenceAndDismissesMenu() throws {
        let url = Self.repoRoot.appendingPathComponent("Curfew/UI/MenuStatusCard.swift")
        let content = try String(contentsOf: url, encoding: .utf8)
        #expect(content.contains("model.settingsDestination = .presence"))
        let dismissCount = content.components(separatedBy: "dismissMenu()").count - 1
        #expect(dismissCount >= 4)
    }

    @Test("GettingStartedView loads opensAtLogin from the model")
    func gettingStartedViewLoadsOpensAtLogin() throws {
        let url = Self.repoRoot.appendingPathComponent("Curfew/UI/GettingStartedView.swift")
        let content = try String(contentsOf: url, encoding: .utf8)
        #expect(content.contains("opensAtLogin = model."))
    }
}
