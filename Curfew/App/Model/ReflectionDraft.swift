import CurfewKit
import Foundation
import Observation

/// One in-memory editing session shared by every display. Prompt snapshots
/// remain stable while editing; this is not a claim of crash-safe persistence.
@Observable
final class ReflectionDraft {
    let prompts: [ReflectionPrompt]
    var values: [UUID: ReflectionValue] = [:]
    /// The evening close-out's one-thing text and Yes/No answer, kept on the
    /// draft so every display shares them and they survive panel switches and
    /// morning unlock.
    var oneThingText: String?
    var oneThingDone: Bool?

    init(prompts: [ReflectionPrompt]) {
        self.prompts = prompts
    }

    /// True when the user has entered a non-blank answer, rating, mood, or
    /// one-thing choice. Empty strings left behind after deleting text do not
    /// trigger a phantom morning carryover.
    var hasMeaningfulContent: Bool {
        if oneThingDone != nil {
            return true
        }
        return values.values.contains { value in
            switch value {
            case .text(let text):
                !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .rating(let rating, _):
                rating >= 1
            case .mood:
                true
            }
        }
    }
}
