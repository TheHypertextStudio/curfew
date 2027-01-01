import CryptoKit
import CurfewKit
import CurfewProtocols
import Foundation

/// How long a typed reason can be. The shared unlock record refuses anything
/// longer, and a reason is never shortened after it is typed, so a reason
/// field stops here.
enum UnlockReason {
    static let maximumCharacters = 500

    static func limitTyped(_ text: String) -> String {
        text.keepingFirst(maximumCharacters)
    }
}

/// One time Curfew was opened early, on this Mac or on another device.
struct EarlyUnlock: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case lock
        case workBlock = "work_block"
        case alarm
    }

    let id: UUID
    let kind: Kind
    let reason: String
    let startsAt: Date
    var durationMinutes: Int?
    var label: String?
    /// A shared `UnlockAuthority` value.
    var authorizedBy = UnlockAuthority.device.rawValue
    /// Empty for an unlock made on this Mac, which may not have an account yet.
    var targetDeviceIDs: [UUID] = []
}

extension EarlyUnlock {
    /// An override the person confirmed on this Mac.
    init(_ event: OverrideEvent) {
        self.init(
            id: Self.derivedID(for: event),
            kind: .lock,
            reason: event.reason.trimmingCharacters(in: .whitespacesAndNewlines),
            startsAt: event.timestamp,
            durationMinutes: event.grantedDurationMinutes
        )
    }

    /// An emergency release. It stops Curfew closing apps and shutting the Mac
    /// down, but the screen stays locked. The shared format has no kind for
    /// that, so the label tells it apart from a lock that was opened.
    init(_ release: BreakGlassRelease) {
        self.init(
            id: release.id,
            kind: .lock,
            reason: release.reason.trimmingCharacters(in: .whitespacesAndNewlines),
            startsAt: release.issuedAt,
            label: "Emergency release"
        )
    }

    /// Whether this opened a night lock, which only an unlabeled one did.
    var openedLock: Bool {
        kind == .lock && label == nil
    }

    /// An unlock allowed from the web or by an assistant, or `nil` when another
    /// device records it. Only the first of the devices it opens does.
    init?(_ override: AccountRemoteOverride, deviceID: UUID) {
        guard override.targetDeviceIDs.first == deviceID else { return nil }
        self.init(
            id: override.overrideID,
            kind: .lock,
            reason: override.reason.trimmingCharacters(in: .whitespacesAndNewlines),
            startsAt: override.startsAt,
            durationMinutes: override.durationMinutes,
            authorizedBy: override.authorizedBy.rawValue,
            targetDeviceIDs: override.targetDeviceIDs
        )
    }

    /// The override log has no IDs, so each comes from the entry. Changing this
    /// text would give entries that are already on the account a second ID.
    private static func derivedID(for event: OverrideEvent) -> UUID {
        let milliseconds = Int64((event.timestamp.timeIntervalSince1970 * 1000).rounded())
        let name = [
            "curfew.unlock.lock", String(milliseconds), String(event.grantedDurationMinutes),
            event.deviceName, event.reason
        ].joined(separator: ":")
        var bytes = Array(SHA256.hash(data: Data(name.utf8)).prefix(16))
        // Version 8 is the one RFC 9562 leaves open to a hash of the caller's choice.
        bytes[6] = bytes[6] & 0x0F | 0x80
        bytes[8] = bytes[8] & 0x3F | 0x80
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}

/// Reads and writes the plaintext of one `unlocks` record. A record outside
/// the shared format is refused both ways, never altered to fit.
enum UnlockRecordCodec {
    static let schemaVersion = 1
    static let maximumLabelCharacters = 200

    private static let canonicalID =
        #"^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z"#

    /// The record to seal, or `nil` when `unlock` does not fit the shared format.
    static func payload(from unlock: EarlyUnlock, deviceID: UUID) -> UnlockRecordV1? {
        guard let kind = UnlockSubject(rawValue: unlock.kind.rawValue),
              let authority = UnlockAuthority(rawValue: unlock.authorizedBy)
        else { return nil }
        let label = unlock.label?.trimmingCharacters(in: .whitespacesAndNewlines)
            .keepingFirst(maximumLabelCharacters)
        let targets = unlock.targetDeviceIDs.isEmpty ? [deviceID] : unlock.targetDeviceIDs
        let record = UnlockRecordV1(
            authorizedBy: authority,
            durationMinutes: unlock.durationMinutes,
            id: unlock.id.uuidString.lowercased(),
            kind: kind,
            label: label?.isEmpty == false ? label : nil,
            reason: unlock.reason,
            schemaVersion: schemaVersion,
            startsAt: ISO8601DateFormatter.curfew.string(from: unlock.startsAt),
            targetDeviceIDS: targets.map { $0.uuidString.lowercased() }
        )
        return fitsSharedFormat(record) ? record : nil
    }

    static func unlock(from plaintext: Data) -> EarlyUnlock? {
        guard let record = try? UnlockRecordV1(data: plaintext), fitsSharedFormat(record),
              let id = UUID(uuidString: record.id),
              let kind = EarlyUnlock.Kind(rawValue: record.kind.rawValue),
              let startsAt = instant(record.startsAt)
        else { return nil }
        return EarlyUnlock(
            id: id, kind: kind, reason: record.reason, startsAt: startsAt,
            durationMinutes: record.durationMinutes, label: record.label,
            authorizedBy: record.authorizedBy.rawValue,
            targetDeviceIDs: record.targetDeviceIDS.compactMap(UUID.init(uuidString:))
        )
    }

    private static func fitsSharedFormat(_ record: UnlockRecordV1) -> Bool {
        record.schemaVersion == schemaVersion
            && isCanonicalID(record.id)
            && hasValidTargets(record.targetDeviceIDS)
            && !record.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && record.reason.unicodeScalars.count <= UnlockReason.maximumCharacters
            && (record.label.map {
                (1 ... maximumLabelCharacters).contains($0.unicodeScalars.count)
            } ?? true)
            && (record.durationMinutes.map { (1 ... 1440).contains($0) } ?? true)
            && instant(record.startsAt) != nil
    }

    private static func hasValidTargets(_ targets: [String]) -> Bool {
        (1 ... 32).contains(targets.count)
            && Set(targets).count == targets.count
            && targets.allSatisfy(isCanonicalID)
    }

    private static func isCanonicalID(_ text: String) -> Bool {
        text.range(of: canonicalID, options: .regularExpression) != nil
    }

    /// The format allows up to nine fraction digits and Foundation reads three.
    private static func instant(_ text: String) -> Date? {
        guard text.hasSuffix("Z") else { return nil }
        let parts = text.dropLast().split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return CheckpointSyncCodec.parseInstant(text) }
        guard (1 ... 9).contains(parts[1].count) else { return nil }
        let milliseconds = parts[1].padding(toLength: 3, withPad: "0", startingAt: 0)
        return CheckpointSyncCodec.parseInstant("\(parts[0]).\(milliseconds)Z")
    }
}

private extension String {
    /// The shared record formats count Unicode characters, as this does.
    func keepingFirst(_ count: Int) -> String {
        guard unicodeScalars.count > count else { return self }
        var kept = String.UnicodeScalarView()
        kept.append(contentsOf: unicodeScalars.prefix(count))
        return String(kept)
    }
}
