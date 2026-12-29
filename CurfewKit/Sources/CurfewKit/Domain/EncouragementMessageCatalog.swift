import Foundation

/// Every line Curfew says at its key moments, in one place, so a theme can
/// swap the voice without touching a view. Views read these lines; none of
/// them write the strings inline.
///
/// A pack has two kinds of line. The lines that carry the voice (the warning
/// lines, the lock's headline, the questions, the greetings) are written per
/// pack. The vocabulary (control labels such as "Call it a day", status lines
/// such as "Curfew is off.") is the same in every pack, because the spec
/// gives one word per thing everywhere. Times are formatted by the locale,
/// never as hard-coded strings.
///
/// ``standard`` is the launch design's "Default voice" table. The person picks
/// a pack in Settings > Rest screen and can rewrite a handful of its lines in
/// their own words; ``applying(_:)`` lays those over the pack.
public struct VoicePack: Equatable, Sendable, Identifiable {
    /// The lines a person can rewrite in their own words: the ones that carry
    /// the voice at the moments people notice it.
    public enum Line: String, CaseIterable, Codable, Sendable {
        case lockedHeadline
        case thirtyMinutes
        case fifteenMinutes
        case fiveMinutes
        case lastMinute
        case sunriseGreeting
        case sunriseQuestion
        case overrideQuestion
    }

    public let id: String
    /// One plain word, as the editor lists it.
    public let name: String
    /// What the voice sounds like, in one short sentence.
    public let summary: String

    // MARK: Warnings

    public private(set) var thirtyMinuteLine: String
    public private(set) var fifteenMinuteLine: String
    public private(set) var fiveMinuteLine: String
    public private(set) var lastMinuteLine: String
    public let presenceTitle: String
    public let presenceBody: String

    // MARK: Locked

    public private(set) var lockedHeadline: String
    public private(set) var overrideQuestion: String
    public let released: String

    // MARK: Evening close-out

    public let closeOutTitle: String
    public let closeOutSubtitle: String
    public let oneThingQuestion: String
    public let noQuestionsTitle: String
    public let noQuestionsDetail: String

    // MARK: Sunrise

    public let leadInHeadline: String
    public private(set) var gateHeadline: String
    public private(set) var gateQuestion: String

    // MARK: The voices

    /// The default voice: dry, firm and short.
    public static let standard = VoicePack(
        id: "default",
        name: String(localized: "Firm", bundle: .module, comment: "Voice pack display name."),
        summary: String(
            localized: "Short and certain.",
            bundle: .module,
            comment: "Firm voice summary."
        ),
        thirtyMinuteLine: String(
            localized: "Start wrapping up.",
            bundle: .module,
            comment: "Firm 30-minute warning line."
        ),
        fifteenMinuteLine: String(
            localized: "Finish this task. Don't start another.",
            bundle: .module,
            comment: "Firm 15-minute warning line."
        ),
        fiveMinuteLine: String(
            localized: "Save all your work.",
            bundle: .module,
            comment: "Firm 5-minute warning line."
        ),
        lastMinuteLine: String(
            localized: "Save now. This Mac is about to lock.",
            bundle: .module,
            comment: "Firm 1-minute warning line."
        ),
        presenceTitle: String(
            localized: "Still with it?",
            bundle: .module,
            comment: "Firm presence nudge title."
        ),
        presenceBody: String(
            localized: "You're at this Mac but haven't touched it in a while. Back to work, or call it a break.",
            bundle: .module,
            comment: "Firm presence nudge body."
        ),
        lockedHeadline: String(
            localized: "That's the day.",
            bundle: .module,
            comment: "Firm lock screen headline."
        ),
        overrideQuestion: String(
            localized: "What can't wait?",
            bundle: .module,
            comment: "Firm override prompt."
        ),
        released: String(
            localized: "Curfew's over. Welcome back.",
            bundle: .module,
            comment: "Firm message after curfew lifts."
        ),
        closeOutTitle: String(
            localized: "Close out the day",
            bundle: .module,
            comment: "Firm evening close-out title."
        ),
        closeOutSubtitle: String(
            localized: "Two minutes now, a head start tomorrow.",
            bundle: .module,
            comment: "Firm evening close-out subtitle."
        ),
        oneThingQuestion: String(
            localized: "Did you do the one thing?",
            bundle: .module,
            comment: "Firm evening one-thing question."
        ),
        noQuestionsTitle: String(
            localized: "No questions tonight.",
            bundle: .module,
            comment: "Firm empty evening reflection title."
        ),
        noQuestionsDetail: String(
            localized: "Add some in Journal once you're back.",
            bundle: .module,
            comment: "Firm empty evening reflection detail."
        ),
        leadInHeadline: String(
            localized: "Nearly morning.",
            bundle: .module,
            comment: "Firm sunrise lead-in headline."
        ),
        gateHeadline: String(
            localized: "Morning.",
            bundle: .module,
            comment: "Firm sunrise gate headline."
        ),
        gateQuestion: String(
            localized: "What is today for?",
            bundle: .module,
            comment: "Firm sunrise gate question."
        )
    )

    /// Every voice Curfew ships, in the order the editor lists them.
    public static let all = [standard, gentle, playful]

    /// The voice a saved choice speaks in.
    public init(_ choice: RestAppearancePreferences.Voice) {
        switch choice {
        case .standard: self = .standard
        case .gentle: self = .gentle
        case .playful: self = .playful
        }
    }

    init(
        id: String, name: String, summary: String,
        thirtyMinuteLine: String, fifteenMinuteLine: String, fiveMinuteLine: String,
        lastMinuteLine: String, presenceTitle: String, presenceBody: String,
        lockedHeadline: String, overrideQuestion: String, released: String,
        closeOutTitle: String, closeOutSubtitle: String, oneThingQuestion: String,
        noQuestionsTitle: String, noQuestionsDetail: String,
        leadInHeadline: String, gateHeadline: String, gateQuestion: String
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.thirtyMinuteLine = thirtyMinuteLine
        self.fifteenMinuteLine = fifteenMinuteLine
        self.fiveMinuteLine = fiveMinuteLine
        self.lastMinuteLine = lastMinuteLine
        self.presenceTitle = presenceTitle
        self.presenceBody = presenceBody
        self.lockedHeadline = lockedHeadline
        self.overrideQuestion = overrideQuestion
        self.released = released
        self.closeOutTitle = closeOutTitle
        self.closeOutSubtitle = closeOutSubtitle
        self.oneThingQuestion = oneThingQuestion
        self.noQuestionsTitle = noQuestionsTitle
        self.noQuestionsDetail = noQuestionsDetail
        self.leadInHeadline = leadInHeadline
        self.gateHeadline = gateHeadline
        self.gateQuestion = gateQuestion
    }

    // MARK: Your own words

    /// The pack's own words for a line the person can rewrite.
    public func line(_ line: Line) -> String {
        switch line {
        case .lockedHeadline: lockedHeadline
        case .thirtyMinutes: thirtyMinuteLine
        case .fifteenMinutes: fifteenMinuteLine
        case .fiveMinutes: fiveMinuteLine
        case .lastMinute: lastMinuteLine
        case .sunriseGreeting: gateHeadline
        case .sunriseQuestion: gateQuestion
        case .overrideQuestion: overrideQuestion
        }
    }

    /// This pack with the person's own words laid over it. A line they left
    /// empty keeps the pack's words.
    public func applying(_ custom: VoiceCustomLines) -> VoicePack {
        var pack = self
        for line in Line.allCases {
            guard let text = custom[line] else { continue }
            switch line {
            case .lockedHeadline: pack.lockedHeadline = text
            case .thirtyMinutes: pack.thirtyMinuteLine = text
            case .fifteenMinutes: pack.fifteenMinuteLine = text
            case .fiveMinutes: pack.fiveMinuteLine = text
            case .lastMinute: pack.lastMinuteLine = text
            case .sunriseGreeting: pack.gateHeadline = text
            case .sunriseQuestion: pack.gateQuestion = text
            case .overrideQuestion: pack.overrideQuestion = text
            }
        }
        return pack
    }
}

/// The person's own words for the lines that carry the voice, kept with the
/// theme on this Mac. Every line is trimmed, held to one line and
/// ``maximumLength`` characters; an empty line means "use the pack's words".
public struct VoiceCustomLines: Equatable, Sendable {
    /// The longest a line may be, in characters.
    public static let maximumLength = 60

    private var storage: [VoicePack.Line: String]

    public init(_ lines: [VoicePack.Line: String] = [:]) {
        self.storage = lines.compactMapValues(Self.normalized)
    }

    /// The person's words for `line`, or nil to use the pack's.
    public subscript(line: VoicePack.Line) -> String? {
        storage[line]
    }

    /// A copy with `line` set to `text`; nil or empty text returns the line
    /// to the pack's words.
    public func setting(_ line: VoicePack.Line, to text: String?) -> VoiceCustomLines {
        var copy = self
        copy.storage[line] = text.flatMap(Self.normalized)
        return copy
    }

    public var isEmpty: Bool {
        storage.isEmpty
    }

    /// How many lines are in the person's words.
    public var count: Int {
        storage.count
    }

    /// Trimmed, on one line, at most ``maximumLength`` characters; nil when
    /// nothing is left.
    public static func normalized(_ text: String) -> String? {
        let oneLine = text.components(separatedBy: .newlines).joined(separator: " ")
        let trimmed = oneLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maximumLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension VoiceCustomLines: Codable {
    /// Stored as an object keyed by line name. Unknown lines and values that
    /// are not text are dropped, so a damaged record keeps its good lines.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode([String: JSONText].self)) ?? [:]
        var lines: [VoicePack.Line: String] = [:]
        for (key, value) in raw {
            guard let line = VoicePack.Line(rawValue: key), let text = value.text else { continue }
            lines[line] = text
        }
        self.init(lines)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Dictionary(uniqueKeysWithValues: storage.map {
            ($0.key.rawValue, $0.value)
        }))
    }

    /// A JSON value that is text, or anything else (read as nil).
    private struct JSONText: Decodable {
        let text: String?

        init(from decoder: Decoder) throws {
            self.text = try? decoder.singleValueContainer().decode(String.self)
        }
    }
}

/// The lock's headline under its old name, for the model code that sets it
/// when the lock begins. Every entry now comes from ``VoicePack``: the lock
/// says one thing, the active voice's headline, instead of rotating status
/// reports.
public enum EncouragementMessageCatalog {
    public static let messages = [VoicePack.standard.lockedHeadline]

    /// Shown after an override returns the Mac.
    public static let postOverride = VoicePack.standard.released

    public static func next(after _: String?, voice: VoicePack = .standard) -> String {
        voice.lockedHeadline
    }
}
