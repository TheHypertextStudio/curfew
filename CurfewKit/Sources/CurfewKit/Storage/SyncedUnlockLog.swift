import Foundation

/// An early unlock that this Mac's activity log does not have: one from another
/// device, one the web or an assistant made here, or an emergency release.
public struct SyncedUnlock: Decodable, Equatable, Sendable {
    /// The device the unlock came from.
    public enum Origin: String, Sendable {
        case thisMac = "this_mac"
        case anotherDevice = "another_device"
    }

    /// `lock`, `work_block` or `alarm`.
    public let kind: String
    public let reason: String
    public let startsAt: Date
    public let durationMinutes: Int?
    /// The name of the work block or alarm, or "Emergency release".
    public let label: String?
    public let origin: Origin

    private enum EntryKeys: String, CodingKey {
        case unlock, recordedHere
    }

    private enum UnlockKeys: String, CodingKey {
        case kind, reason, startsAt, durationMinutes, label
    }

    public init(from decoder: Decoder) throws {
        let entry = try decoder.container(keyedBy: EntryKeys.self)
        self.origin = try entry.decode(Bool.self, forKey: .recordedHere) ? .thisMac : .anotherDevice
        let unlock = try entry.nestedContainer(keyedBy: UnlockKeys.self, forKey: .unlock)
        self.kind = try unlock.decode(String.self, forKey: .kind)
        self.reason = try unlock.decode(String.self, forKey: .reason)
        self.startsAt = try unlock.decode(Date.self, forKey: .startsAt)
        self.durationMinutes = try unlock.decodeIfPresent(Int.self, forKey: .durationMinutes)
        self.label = try unlock.decodeIfPresent(String.self, forKey: .label)
    }

    /// One line for a list, such as "Work block ended early on another device:
    /// Writing. Reason: Done early."
    public var summary: String {
        let place = origin == .anotherDevice ? " on another device" : ""
        let minutes = durationMinutes.map { " for \($0) min" } ?? ""
        let what = switch kind {
        case "work_block": "Work block ended early\(place)" + (label.map { ": \($0)" } ?? "")
        case "alarm": "Alarm stopped early\(place)" + (label.map { ": \($0)" } ?? "")
        default: (label ?? "Lock opened early") + place + minutes
        }
        return "\(what). Reason: \(reason)"
    }
}

/// Reads the early unlocks that the app keeps in ``SharedPaths/syncedUnlocks``.
public enum SyncedUnlockLog {
    /// The unlocks in `range`, oldest first, or none when the app has not kept
    /// any yet. Throws when the file exists and cannot be read.
    public static func unlocks(
        in range: ClosedRange<Date>, at url: URL = SharedPaths.syncedUnlocks
    ) throws -> [SyncedUnlock] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([SyncedUnlock].self, from: Data(contentsOf: url))
            .filter { range.contains($0.startsAt) }
            .sorted { $0.startsAt < $1.startsAt }
    }
}

public extension SharedPaths {
    /// Early unlocks that are not in this Mac's own activity log, such as those
    /// from other devices on the account.
    static var syncedUnlocks: URL {
        applicationSupport.appendingPathComponent("synced-unlocks.json")
    }
}
