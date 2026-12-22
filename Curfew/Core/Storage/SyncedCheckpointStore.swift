import CurfewKit
import CurfewProtocols
import Foundation
import OSLog

private let syncedCheckpointLogger = Logger(
    subsystem: "studio.hypertext.curfew", category: "synced-checkpoints"
)

/// Answers to a checkpoint that another device asked, kept so the Journal can
/// show them while this Mac is offline.
struct SyncedCheckpointEntry: Codable, Equatable, Identifiable {
    struct Answer: Codable, Equatable {
        let prompt: String
        let text: String
    }

    let id: UUID
    let checkpointName: String
    let askedAt: Date
    let answers: [Answer]
}

extension SyncedCheckpointEntry {
    /// `nil` for an entry with nothing to read, such as a skipped or missed one.
    init?(_ entry: CheckpointEntryV1) {
        let answers = entry.answers.map {
            Answer(prompt: $0.prompt, text: Self.text(for: $0))
        }
        guard entry.status == .answered, !answers.isEmpty,
              let id = UUID(uuidString: entry.id),
              let askedAt = CheckpointSyncCodec.parseInstant(entry.askedAt)
        else { return nil }
        self.init(
            id: id, checkpointName: entry.checkpointName, askedAt: askedAt, answers: answers
        )
    }

    private static func text(for answer: CheckpointAnswerV1) -> String {
        switch answer.value {
        case .bool(let value): value ? "Yes" : "No"
        case .integer(let value): answer.scaleMax.map { "\(value) of \($0)" } ?? "\(value)"
        case .string(let value): value
        }
    }
}

/// Holds the entries in memory and mirrors them to one private JSON file.
/// A failed read or write is logged, because the account still has every entry.
@MainActor
final class SyncedCheckpointStore {
    private let url: URL?
    private(set) var entries: [SyncedCheckpointEntry]

    /// Pass `nil` to keep entries in memory only, as tests and demos do.
    init(url: URL?) {
        self.url = url
        self.entries = url.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([SyncedCheckpointEntry].self, from: $0) } ?? []
    }

    /// Adds or replaces entries by id and drops the ones asked before `cutoff`.
    func merge(_ incoming: [SyncedCheckpointEntry], keepingSince cutoff: Date) {
        var byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        for entry in incoming {
            byID[entry.id] = entry
        }
        let merged = byID.values
            .filter { $0.askedAt >= cutoff }
            .sorted { ($0.askedAt, $0.id.uuidString) < ($1.askedAt, $1.id.uuidString) }
        guard merged != entries else { return }
        entries = merged
        guard let url else { return }
        do {
            try JSONEncoder().encode(merged).write(to: url, options: .atomic)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: url.path
            )
        } catch {
            syncedCheckpointLogger.error(
                "Could not save synced checkpoints: \(String(describing: error))"
            )
        }
    }
}
