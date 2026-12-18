import CurfewKit
import Foundation

/// Settings destinations. Existing raw values stay stable for callers.
enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case enforcement
    case restScreen
    case sunrise
    case commitments
    case presence
    case shutdown
    case protectedWork
    case workBlocks
    case account
    case integrations
    case advanced
    case about

    static var warnings: Self {
        .enforcement
    }

    /// Sidebar groups, in display order. Every section must appear exactly once so no
    /// settings page is reachable only through an in-app handoff.
    static let sidebarGroups: [[Self]] = [
        [
            .general, .enforcement, .restScreen, .sunrise, .commitments, .presence, .shutdown,
            .protectedWork, .workBlocks
        ],
        [.account, .integrations],
        [.advanced, .about]
    ]

    /// The sidebar the running build shows. Commitments stay out of it until
    /// ``FeatureFlags/commitmentsEnabled`` turns them on.
    static func sidebarGroups(for flags: FeatureFlags) -> [[Self]] {
        sidebarGroups.map { group in
            group.filter { $0 != .commitments || flags.commitmentsEnabled }
        }
    }

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .general: "Protection"
        case .enforcement: "Warnings and limits"
        case .restScreen: "Rest screen"
        case .sunrise: "Sunrise"
        case .commitments: "Commitments"
        case .presence: "Presence"
        case .shutdown: "Shutdown"
        case .protectedWork: "Protected work"
        case .workBlocks: "Work blocks"
        case .account: "Account"
        case .integrations: "Integrations"
        case .advanced: "Advanced"
        case .about: "About"
        }
    }

    var icon: String {
        switch self {
        case .general: "shield.lefthalf.filled"
        case .enforcement: "bell.fill"
        case .restScreen: "moon.stars.fill"
        case .sunrise: "sunrise.fill"
        case .commitments: "checkmark.circle.fill"
        case .presence: "person.crop.rectangle.fill"
        case .shutdown: "power"
        case .protectedWork: "terminal.fill"
        case .workBlocks: "square.stack.3d.up.fill"
        case .account: "person.crop.circle.fill"
        case .integrations: "puzzlepiece.extension.fill"
        case .advanced: "slider.horizontal.3"
        case .about: "info.circle.fill"
        }
    }
}
