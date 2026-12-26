import CurfewKit
import Foundation
import OSLog

private let syncedUnlockLogger = Logger(
    subsystem: "studio.hypertext.curfew", category: "synced-unlocks"
)

/// Early unlocks that are not in this Mac's override log: those from other
/// devices, and those the web or an assistant made here. They are kept so the
/// Journal can show them while this Mac is offline.
@MainActor
final class SyncedUnlockStore {
    private struct Entry: Codable, Equatable {
        let unlock: EarlyUnlock
        /// This Mac has to send it to the account.
        let recordedHere: Bool
    }

    static var defaultURL: URL {
        SharedPaths.applicationSupport.appendingPathComponent("synced-unlocks.json")
    }

    private let url: URL?
    private var entries: [Entry]

    /// Pass `nil` to keep unlocks in memory only, as tests and demos do.
    init(url: URL?) {
        self.url = url
        self.entries = url.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    var unlocks: [EarlyUnlock] {
        entries.map(\.unlock)
    }

    var recordedHere: [EarlyUnlock] {
        entries.filter(\.recordedHere).map(\.unlock)
    }

    /// Keeps an unlock the web or an assistant made on this Mac. Returns
    /// whether it is new, because the account repeats an active one.
    func record(_ unlock: EarlyUnlock) -> Bool {
        guard !entries.contains(where: { $0.unlock.id == unlock.id }) else { return false }
        save(entries + [Entry(unlock: unlock, recordedHere: true)])
        return true
    }

    /// Adds unlocks by ID, never replacing one, and drops those before `cutoff`.
    func merge(_ incoming: [EarlyUnlock], keepingSince cutoff: Date) {
        var known = Set(entries.map(\.unlock.id))
        let new = incoming.filter { known.insert($0.id).inserted }
            .map { Entry(unlock: $0, recordedHere: false) }
        save((entries + new).filter { $0.unlock.startsAt >= cutoff })
    }

    private func save(_ updated: [Entry]) {
        let sorted = updated.sorted {
            ($0.unlock.startsAt, $0.unlock.id.uuidString)
                < ($1.unlock.startsAt, $1.unlock.id.uuidString)
        }
        guard sorted != entries else { return }
        entries = sorted
        guard let url else { return }
        do {
            try JSONEncoder().encode(sorted).write(to: url, options: .atomic)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: url.path
            )
        } catch {
            syncedUnlockLogger.error("Could not save synced unlocks: \(String(describing: error))")
        }
    }
}
