import CurfewKit
import Foundation

/// Static copy and section ordering shared by Settings → Integrations and its tests.
enum SettingsIntegrationCopy {
    enum IntegrationSection: Hashable {
        case localAI
        case requestHandling
        case taskBrowser
        case helper
    }

    static let integrationSectionOrder: [IntegrationSection] = [
        .localAI,
        .requestHandling,
        .taskBrowser,
        .helper
    ]

    static let localAISectionTitle = String(
        localized: "AI assistants on this Mac",
        comment: "Settings section title for local AI integrations."
    )

    static let localAIExplanation = String(
        localized: """
        While enabled, local assistants can read your Curfew status, schedule, activity, \
        and reflection text. They can't end the lock or turn off Curfew.
        """,
        comment: "Explanation of what local AI assistants can read."
    )

    static let localAIAuthorityDetails = String(
        localized: """
        While this switch is on, connected AI assistants can read your Curfew status, schedule, \
        activity, and reflections. Reflection text is shared with the assistant when it asks. \
        Assistants can ask for more time or a schedule change; Curfew follows the choice below. \
        They can't grant an override, end the lock or turn off Curfew.

        If “Let AI assistants declare work in progress” is on in Protected work settings, an \
        assistant can postpone shutdown for the configured time without asking. This keeps the \
        task running but never unlocks the screen.
        """,
        comment: "Detailed explanation of local AI assistant authority."
    )

    static let localAISetupExplanation = String(
        localized: """
        Choose Add to Claude Desktop for automatic setup. Use Copy Configuration only when \
        setting up another compatible desktop app.
        """,
        comment: "Setup guidance for local AI assistants."
    )
}
