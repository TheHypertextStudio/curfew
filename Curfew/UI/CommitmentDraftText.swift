import CurfewKit
import Foundation

/// The words the Commitments page uses for a draft, its category and its
/// progress, and the fixed-day clock times its time pickers edit.
enum CommitmentDraftText {
    static func categoryTitle(
        _ category: DocketTimeCategories.Category,
        in categories: [DocketTimeCategories.Category]
    ) -> String {
        let prefix = category.parentID.flatMap { id in
            categories.first(where: { $0.id == id })?.name
        }.map { "\($0) / " } ?? ""
        return prefix + category.name + (category.archived ? " (archived)" : "")
    }

    static func progress(
        _ evaluation: CommitmentTimeGoal.Evaluation,
        goal: CommitmentTimeGoal
    ) -> String {
        switch evaluation {
        case .inactive: "Outside this commitment’s scheduled time."
        case .unavailable: "Progress isn’t available. Try checking again."
        case .measured(let elapsed, _):
            "\(elapsed / 60000) of \(goal.targetMilliseconds / 60000) minutes tracked."
        }
    }

    static func summary(
        _ goal: CommitmentTimeGoal,
        categories: [DocketTimeCategories.Category]
    ) -> String {
        let direction = goal.limit == .minimum ? "At least" : "At most"
        let days = Weekday.allCases.filter { goal.schedule.weekdays.contains($0) }
            .map { $0.localizedShortName() }.formatted(.list(type: .and))
        let category = goal.filter.categoryID.map { id in
            categories.first(where: { $0.id == id })
                .map { categoryTitle($0, in: categories) } ?? "Selected category"
        } ?? "All tracked time"
        return "\(direction) \(goal.targetMilliseconds / 60000) min · \(category) · \(days)"
    }

    static func minute(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// A clock time on one fixed day, so the picker's value never depends on
    /// today's date or its daylight-saving offset.
    static func time(_ minute: Int) -> Date {
        var components = DateComponents()
        components.calendar = Calendar.current
        components.year = 2025
        components.month = 1
        components.day = 15
        components.hour = minute / 60
        components.minute = minute % 60
        return components.date ?? Date()
    }
}
