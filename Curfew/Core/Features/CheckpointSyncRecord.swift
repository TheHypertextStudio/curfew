import CurfewKit
import CurfewProtocols
import Foundation

/// Converts Mac reflections and prompt sets to and from the shared
/// `curfew-protocols` 0.1.0 checkpoint wire format (`checkpoints` and
/// `checkpoint_entries` encrypted namespaces).
enum CheckpointSyncCodec {
    static let schemaVersion = 1

    /// Stable canonical UUIDs so every Mac maps its built-in morning and evening
    /// reflection gates to the same checkpoint record ID.
    static func builtInCheckpointID(for gate: ReflectionGate) -> UUID {
        switch gate {
        case .morning: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
        case .evening: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
        }
    }

    static let allWeekdays: [CurfewProtocols.Weekday] = [
        .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday
    ]

    static func definitionPayload(
        gate: ReflectionGate,
        prompts: [ReflectionPrompt],
        enabled: Bool = true,
        deleted: Bool = false
    ) -> CheckpointDefinitionV1 {
        let triggerKind: CheckpointTriggerV1Kind = gate == .morning ? .dayStart : .bedtime
        let questions = prompts.map(questionPayload(from:))
        return CheckpointDefinitionV1(
            cue: nil,
            deleted: deleted ? true : nil,
            enabled: enabled,
            id: builtInCheckpointID(for: gate).uuidString.lowercased(),
            name: gate.displayName,
            questions: questions,
            schemaVersion: schemaVersion,
            trigger: CheckpointTriggerV1(
                kind: triggerKind,
                time: nil,
                end: nil,
                start: nil,
                everyMinutes: nil,
                from: nil,
                until: nil
            ),
            weekdays: allWeekdays
        )
    }

    static func encodeDefinition(_ payload: CheckpointDefinitionV1) throws -> Data {
        try payload.jsonData()
    }

    static func decodeDefinition(_ plaintext: Data) throws -> CheckpointDefinitionV1 {
        let payload = try CheckpointDefinitionV1(data: plaintext)
        guard payload.schemaVersion == schemaVersion else {
            throw NativeAccountSyncError.invalidResponse
        }
        return payload
    }

    static func entryPayload(
        from reflection: Reflection,
        calendar: Calendar = .current
    ) -> CheckpointEntryV1 {
        let askedAt = formatUTCInstant(reflection.timestamp)
        let components = calendar.dateComponents([.year, .month, .day], from: reflection.timestamp)
        let askedOn = String(
            format: "%04d-%02d-%02d",
            components.year ?? 1970,
            components.month ?? 1,
            components.day ?? 1
        )
        let answers = reflection.answers.compactMap(answerPayload(from:))
        return CheckpointEntryV1(
            answers: answers,
            askedAt: askedAt,
            askedOn: askedOn,
            checkpointID: builtInCheckpointID(for: reflection.gate).uuidString.lowercased(),
            checkpointName: reflection.gate.displayName,
            id: reflection.id.uuidString.lowercased(),
            resolvedAt: askedAt,
            schemaVersion: schemaVersion,
            status: .answered
        )
    }

    static func encodeEntry(_ payload: CheckpointEntryV1) throws -> Data {
        try payload.jsonData()
    }

    static func decodeEntry(_ plaintext: Data) throws -> CheckpointEntryV1 {
        let payload = try CheckpointEntryV1(data: plaintext)
        guard payload.schemaVersion == schemaVersion else {
            throw NativeAccountSyncError.invalidResponse
        }
        return payload
    }

    /// The Mac reflection behind an entry, or `nil` when the entry came from a
    /// checkpoint this Mac does not ask, such as one made on a phone.
    static func reflection(from entry: CheckpointEntryV1) -> Reflection? {
        guard entry.status == .answered,
              let id = UUID(uuidString: entry.id),
              let checkpointID = UUID(uuidString: entry.checkpointID),
              let gate = ReflectionGate.allCases
                  .first(where: { builtInCheckpointID(for: $0) == checkpointID }),
              let timestamp = parseInstant(entry.askedAt)
        else { return nil }
        return Reflection(
            id: id, timestamp: timestamp, gate: gate,
            answers: entry.answers.compactMap(reflectionAnswer(from:))
        )
    }

    static func parseInstant(_ text: String) -> Date? {
        ISO8601DateFormatter.curfewFractional.date(from: text)
            ?? ISO8601DateFormatter.curfew.date(from: text)
    }

    private static func reflectionAnswer(from answer: CheckpointAnswerV1) -> ReflectionAnswer? {
        guard let promptID = UUID(uuidString: answer.questionID) else { return nil }
        let value: ReflectionValue
        switch (answer.kind, answer.value) {
        case (.text, .string(let text)): value = .text(text)
        case (.rating, .integer(let rating)):
            value = .rating(value: rating, scale: answer.scaleMax ?? 5)
        case (.choice, .string(let label)):
            guard let mood = ReflectionMood(rawValue: label) else { return nil }
            value = .mood(mood)
        default: return nil
        }
        return ReflectionAnswer(
            promptID: promptID, promptTextSnapshot: answer.prompt, value: value
        )
    }

    private static func questionPayload(from prompt: ReflectionPrompt) -> CheckpointQuestionV1 {
        let id = prompt.id.uuidString.lowercased()
        switch prompt.kind {
        case .rating:
            return CheckpointQuestionV1(
                highLabel: nil,
                id: id,
                kind: .rating,
                lowLabel: nil,
                prompt: prompt.text,
                scaleMax: max(3, min(10, prompt.ratingMax)),
                options: nil
            )
        case .mood:
            return CheckpointQuestionV1(
                highLabel: nil,
                id: id,
                kind: .choice,
                lowLabel: nil,
                prompt: prompt.text,
                scaleMax: nil,
                options: ReflectionMood.allCases.map(\.rawValue)
            )
        case .text:
            return CheckpointQuestionV1(
                highLabel: nil,
                id: id,
                kind: .text,
                lowLabel: nil,
                prompt: prompt.text,
                scaleMax: nil,
                options: nil
            )
        }
    }

    private static func answerPayload(from answer: ReflectionAnswer) -> CheckpointAnswerV1? {
        let questionID = answer.promptID.uuidString.lowercased()
        switch answer.value {
        case .text(let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return CheckpointAnswerV1(
                kind: .text,
                prompt: answer.promptTextSnapshot,
                questionID: questionID,
                scaleMax: nil,
                value: .string(text)
            )
        case .rating(let value, let scale):
            return CheckpointAnswerV1(
                kind: .rating,
                prompt: answer.promptTextSnapshot,
                questionID: questionID,
                scaleMax: max(3, min(10, scale)),
                value: .integer(value)
            )
        case .mood(let mood):
            return CheckpointAnswerV1(
                kind: .choice,
                prompt: answer.promptTextSnapshot,
                questionID: questionID,
                scaleMax: nil,
                value: .string(mood.rawValue)
            )
        }
    }

    private static func formatUTCInstant(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}

/// Seals completed reflections into the ordered encrypted-record outbox for
/// delivery to `/sync/records`.
@MainActor
final class CheckpointSyncPublisher {
    private static let maximumQueued = 50
    private let keyStore: AccountDeviceKeyStore
    private let outboxURL: URL
    private let now: () -> Date

    init(
        keyStore: AccountDeviceKeyStore,
        outboxURL: URL = SharedPaths.applicationSupport
            .appendingPathComponent("encrypted-record-outbox.json"),
        now: @escaping () -> Date = Date.init
    ) {
        self.keyStore = keyStore
        self.outboxURL = outboxURL
        self.now = now
    }

    /// Queues each reflection the outbox has never held. A finished reflection does
    /// not change, so one record per reflection is enough. Returns whether it queued any.
    func enqueue(
        _ reflections: [Reflection],
        enrollment: CurfewKit.AccountDeviceEnrollment
    ) throws -> Bool {
        let outbox = EncryptedRecordOutbox(url: outboxURL, writerDeviceID: enrollment.deviceID)
        // Leaves outbox room for schedule and commitment records during a long first upload.
        var room = try Self.maximumQueued - (outbox.pending().count)
        var queuedAny = false
        for reflection in reflections where room > 0 {
            guard try !outbox.hasVersionedRecord(reflection.id) else { continue }
            try enqueueEntry(
                CheckpointSyncCodec.entryPayload(from: reflection), enrollment: enrollment
            )
            room -= 1
            queuedAny = true
        }
        return queuedAny
    }

    private func enqueueEntry(
        _ entry: CheckpointEntryV1,
        enrollment: CurfewKit.AccountDeviceEnrollment
    ) throws {
        guard let keys = try keyStore.load(deviceID: enrollment.deviceID),
              let recordID = UUID(uuidString: entry.id),
              enrollment.keyEpoch > 0
        else { throw NativeAccountSyncError.missingCredentials }
        let outbox = EncryptedRecordOutbox(url: outboxURL, writerDeviceID: enrollment.deviceID)
        _ = try outbox.enqueueVersioned(
            recordID: recordID,
            newRecordOnly: true
        ) { counter, version in
            let record = try AccountRecordCrypto().seal(
                entry,
                namespace: .checkpointEntries,
                recordID: recordID,
                version: version,
                writerCounter: counter,
                writerDeviceID: enrollment.deviceID,
                keyEpoch: enrollment.keyEpoch,
                updatedAt: now(),
                keys: keys
            )
            return try record.wireRecord().jsonData()
        }
    }
}
