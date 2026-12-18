import CurfewKit
import Foundation

/// Settings destinations. Existing raw values stay stable for callers.
enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case enforcement
    case restScreen
    case shutdown
    case sunrise
    case workBlocks
    case commitments
    case protectedWork
    case presence
    case account
    case integrations
    case advanced
    case about

    static var warnings: Self {
        .enforcement
    }

    /// Sidebar groups, in display order. Every section must appear exactly once so no
    /// settings page is reachable only through an in-app handoff.
    /// Presence sits under Work because its reminders run during the working
    /// day and never during a lockout.
    static let sidebarGroups: [SettingsSidebarGroup] = [
        .init(title: "Tonight", sections: [.general, .enforcement, .restScreen, .shutdown]),
        .init(title: "Mornings", sections: [.sunrise]),
        .init(title: "Work", sections: [.workBlocks, .commitments, .protectedWork, .presence]),
        .init(title: nil, sections: [.account, .integrations]),
        .init(title: nil, sections: [.advanced, .about])
    ]

    /// The sidebar the running build shows. Commitments stay out of it until
    /// ``FeatureFlags/commitmentsEnabled`` turns them on.
    static func sidebarGroups(for flags: FeatureFlags) -> [SettingsSidebarGroup] {
        sidebarGroups.map { group in
            .init(
                title: group.title,
                sections: group.sections.filter { $0 != .commitments || flags.commitmentsEnabled }
            )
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

/// One titled run of pages in the Settings sidebar.
struct SettingsSidebarGroup: Hashable {
    let title: String?
    let sections: [SettingsSection]
}
