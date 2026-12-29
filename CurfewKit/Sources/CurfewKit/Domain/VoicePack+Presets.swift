import Foundation

public extension VoicePack {
    /// Warm and unhurried, and just as certain about the stop.
    static let gentle = VoicePack(
        id: "gentle",
        name: String(localized: "Gentle", bundle: .module, comment: "Voice pack display name."),
        summary: String(
            localized: "Warm and unhurried.",
            bundle: .module,
            comment: "Gentle voice summary."
        ),
        thirtyMinuteLine: String(
            localized: "Choose what to finish. The rest can wait.",
            bundle: .module,
            comment: "Gentle 30-minute warning line."
        ),
        fifteenMinuteLine: String(
            localized: "Find a good place to stop.",
            bundle: .module,
            comment: "Gentle 15-minute warning line."
        ),
        fiveMinuteLine: String(
            localized: "Save your work.",
            bundle: .module,
            comment: "Gentle 5-minute warning line."
        ),
        lastMinuteLine: String(
            localized: "Time to rest.",
            bundle: .module,
            comment: "Gentle 1-minute warning line."
        ),
        presenceTitle: String(
            localized: "Still here?",
            bundle: .module,
            comment: "Gentle presence nudge title."
        ),
        presenceBody: String(
            localized: "You're at this Mac but haven't touched it in a while. Pick it back up, or take a proper break.",
            bundle: .module,
            comment: "Gentle presence nudge body."
        ),
        lockedHeadline: String(
            localized: "That's enough for today.",
            bundle: .module,
            comment: "Gentle lock screen headline."
        ),
        overrideQuestion: String(
            localized: "What do you need to finish?",
            bundle: .module,
            comment: "Gentle override prompt."
        ),
        released: String(
            localized: "Curfew's over. Good to see you.",
            bundle: .module,
            comment: "Gentle message after curfew lifts."
        ),
        closeOutTitle: String(
            localized: "Before you go",
            bundle: .module,
            comment: "Gentle evening close-out title."
        ),
        closeOutSubtitle: String(
            localized: "A few minutes now make tomorrow easier.",
            bundle: .module,
            comment: "Gentle evening close-out subtitle."
        ),
        oneThingQuestion: String(
            localized: "Did you get to the one thing?",
            bundle: .module,
            comment: "Gentle evening one-thing question."
        ),
        noQuestionsTitle: String(
            localized: "Nothing to answer tonight.",
            bundle: .module,
            comment: "Gentle empty evening reflection title."
        ),
        noQuestionsDetail: String(
            localized: "You can add questions in Journal later.",
            bundle: .module,
            comment: "Gentle empty evening reflection detail."
        ),
        leadInHeadline: String(
            localized: "Morning is close.",
            bundle: .module,
            comment: "Gentle sunrise lead-in headline."
        ),
        gateHeadline: String(
            localized: "Good morning.",
            bundle: .module,
            comment: "Gentle sunrise gate headline."
        ),
        gateQuestion: String(
            localized: "What matters most today?",
            bundle: .module,
            comment: "Gentle sunrise gate question."
        )
    )

    /// Wry, with a straight face. The joke is how sure it is.
    static let playful = VoicePack(
        id: "playful",
        name: String(localized: "Playful", bundle: .module, comment: "Voice pack display name."),
        summary: String(
            localized: "Wry, with a straight face.",
            bundle: .module,
            comment: "Playful voice summary."
        ),
        thirtyMinuteLine: String(
            localized: "Half an hour. Pick your battles.",
            bundle: .module,
            comment: "Playful 30-minute warning line."
        ),
        fifteenMinuteLine: String(
            localized: "Land the plane. No new flights.",
            bundle: .module,
            comment: "Playful 15-minute warning line."
        ),
        fiveMinuteLine: String(
            localized: "Save it. Then save it again.",
            bundle: .module,
            comment: "Playful 5-minute warning line."
        ),
        lastMinuteLine: String(
            localized: "Pencils down.",
            bundle: .module,
            comment: "Playful 1-minute warning line."
        ),
        presenceTitle: String(
            localized: "Hello?",
            bundle: .module,
            comment: "Playful presence nudge title."
        ),
        presenceBody: String(
            localized: "You're at this Mac but haven't touched it in a while. Back to it, or make the break official.",
            bundle: .module,
            comment: "Playful presence nudge body."
        ),
        lockedHeadline: String(
            localized: "Closed for the night.",
            bundle: .module,
            comment: "Playful lock screen headline."
        ),
        overrideQuestion: String(
            localized: "What's on fire?",
            bundle: .module,
            comment: "Playful override prompt."
        ),
        released: String(
            localized: "Curfew's over. This Mac is yours again.",
            bundle: .module,
            comment: "Playful message after curfew lifts."
        ),
        closeOutTitle: String(
            localized: "Before lights out",
            bundle: .module,
            comment: "Playful evening close-out title."
        ),
        closeOutSubtitle: String(
            localized: "Leave a note for tomorrow's you.",
            bundle: .module,
            comment: "Playful evening close-out subtitle."
        ),
        oneThingQuestion: String(
            localized: "Did the one thing happen?",
            bundle: .module,
            comment: "Playful evening one-thing question."
        ),
        noQuestionsTitle: String(
            localized: "No homework tonight.",
            bundle: .module,
            comment: "Playful empty evening reflection title."
        ),
        noQuestionsDetail: String(
            localized: "Add questions in Journal when you're back.",
            bundle: .module,
            comment: "Playful empty evening reflection detail."
        ),
        leadInHeadline: String(
            localized: "Almost time.",
            bundle: .module,
            comment: "Playful sunrise lead-in headline."
        ),
        gateHeadline: String(
            localized: "New day.",
            bundle: .module,
            comment: "Playful sunrise gate headline."
        ),
        gateQuestion: String(
            localized: "What's the one thing today?",
            bundle: .module,
            comment: "Playful sunrise gate question."
        )
    )
}
