import CurfewKit
import CurfewProtocols
import Foundation

/// Decodes the body of an `account_settings` record, which is the
/// `AccountScheduleV1` shape published in curfew-protocols 0.0.16.
///
/// The generated Codable type covers required fields, types, and the mode enum.
/// This reader adds the rules JSON Schema states that Codable does not:
/// `schemaVersion` 1, no unknown keys, the `HH:MM` LocalTime pattern, a
/// 1–1440 hours limit, and an empty exception object. Any violation rejects
/// the whole record, because a schedule that half decodes could loosen
/// enforcement on this Mac.
enum AccountSettingsSchedulePayload {
    private static let topLevelKeys: Set = ["schemaVersion", "days"]
    private static let dayKeys: Set = [
        "isDayOff", "lockTime", "unlockTime", "mode", "hoursLimitMinutes", "exception"
    ]
    private static let dayNames: Set = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"
    ]

    static func payload(from schedule: CurfewKit.WeeklySchedule) throws -> AccountScheduleV1 {
        let days = try AccountScheduleDaysV1(
            friday: dayPayload(from: schedule.rule(for: .friday)),
            monday: dayPayload(from: schedule.rule(for: .monday)),
            saturday: dayPayload(from: schedule.rule(for: .saturday)),
            sunday: dayPayload(from: schedule.rule(for: .sunday)),
            thursday: dayPayload(from: schedule.rule(for: .thursday)),
            tuesday: dayPayload(from: schedule.rule(for: .tuesday)),
            wednesday: dayPayload(from: schedule.rule(for: .wednesday))
        )
        return AccountScheduleV1(days: days, schemaVersion: 1)
    }

    static func encode(_ schedule: CurfewKit.WeeklySchedule) throws -> Data {
        try payload(from: schedule).jsonData()
    }

    static func schedule(from plaintext: Data) throws -> CurfewKit.WeeklySchedule {
        try rejectUnknownKeys(in: plaintext)
        let payload = try AccountScheduleV1(data: plaintext)
        guard payload.schemaVersion == 1 else { throw NativeAccountSyncError.invalidResponse }
        let days = payload.days
        return try CurfewKit.WeeklySchedule(rules: [
            .monday: rule(from: days.monday),
            .tuesday: rule(from: days.tuesday),
            .wednesday: rule(from: days.wednesday),
            .thursday: rule(from: days.thursday),
            .friday: rule(from: days.friday),
            .saturday: rule(from: days.saturday),
            .sunday: rule(from: days.sunday)
        ])
    }

    /// Codable ignores keys it does not model, and `additionalProperties`
    /// is false at every level of the schema.
    private static func rejectUnknownKeys(in plaintext: Data) throws {
        guard let object = try JSONSerialization.jsonObject(with: plaintext) as? [String: Any],
              Set(object.keys).isSubset(of: topLevelKeys),
              let days = object["days"] as? [String: Any],
              Set(days.keys).isSubset(of: dayNames)
        else { throw NativeAccountSyncError.invalidResponse }
        for case let day as [String: Any] in days.values {
            guard Set(day.keys).isSubset(of: dayKeys) else {
                throw NativeAccountSyncError.invalidResponse
            }
            if let exception = day["exception"], !(exception is NSNull) {
                guard let fields = exception as? [String: Any], fields.isEmpty else {
                    throw NativeAccountSyncError.invalidResponse
                }
            }
        }
    }

    private static func rule(from day: AccountScheduleDayV1) throws -> DayRule {
        guard let lock = minutes(day.lockTime), let unlock = minutes(day.unlockTime) else {
            throw NativeAccountSyncError.invalidResponse
        }
        if let limit = day.hoursLimitMinutes, !(1 ... 1440).contains(limit) {
            throw NativeAccountSyncError.invalidResponse
        }
        let mode: CurfewMode = switch day.mode {
        case .time: .time
        case .hours: .hours
        case .combined: .combined
        }
        return DayRule(
            isDayOff: day.isDayOff,
            lockMinutes: lock,
            unlockMinutes: unlock,
            mode: mode,
            hoursLimitMinutes: day.hoursLimitMinutes,
            exception: day.exception.map { _ in DayRuleException() }
        )
    }

    private static func dayPayload(from rule: DayRule) throws -> AccountScheduleDayV1 {
        if let limit = rule.hoursLimitMinutes, !(1 ... 1440).contains(limit) {
            throw NativeAccountSyncError.invalidResponse
        }
        let mode: AccountScheduleModeV1 = switch rule.mode {
        case .time: .time
        case .hours: .hours
        case .combined: .combined
        }
        return AccountScheduleDayV1(
            exception: rule.exception.map { _ in AccountScheduleExceptionV1() },
            hoursLimitMinutes: rule.hoursLimitMinutes,
            isDayOff: rule.isDayOff,
            lockTime: formatMinutes(rule.lockMinutes),
            mode: mode,
            unlockTime: formatMinutes(rule.unlockMinutes)
        )
    }

    private static func formatMinutes(_ total: Int) -> String {
        let normalized = ((total % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", normalized / 60, normalized % 60)
    }

    /// The protocol's `LocalTime` pattern, `^([01][0-9]|2[0-3]):[0-5][0-9]$`.
    private static func minutes(_ text: String) -> Int? {
        let digits = Array(text.utf8)
        guard digits.count == 5, digits[2] == UInt8(ascii: ":"),
              [0, 1, 3, 4].allSatisfy({ (48 ... 57).contains(digits[$0]) }),
              let hour = Int(text.prefix(2)), let minute = Int(text.suffix(2)),
              hour < 24, minute < 60
        else { return nil }
        return hour * 60 + minute
    }
}

/// The newest settings record version this Mac has accepted, per record.
///
/// Kept in the account secret store so a coordinator cannot replay an older
/// signed record after a relaunch and roll the schedule back.
struct AccountSettingsVersionLedger {
    private static let key = "account-settings-accepted-versions"

    private struct Entry: Codable, Equatable {
        let version: Int
        let signature: String
    }

    let secretStore: any AccountSecretStoring

    enum Decision: Equatable {
        case apply
        case alreadyAccepted
    }

    /// Rejects an older version, and a different record that reuses an
    /// accepted version number.
    func check(_ record: AccountEncryptedRecord) throws -> Decision {
        guard let accepted = try entries()[record.recordID.uuidString.lowercased()] else {
            return .apply
        }
        if record.version > accepted.version {
            return .apply
        }
        guard record.version == accepted.version, record.signature == accepted.signature else {
            throw NativeAccountSyncError.invalidResponse
        }
        return .alreadyAccepted
    }

    func acceptedVersion(for recordID: UUID) throws -> Int {
        try entries()[recordID.uuidString.lowercased()]?.version ?? 0
    }

    func accept(_ record: AccountEncryptedRecord) throws {
        var all = try entries()
        all[record.recordID.uuidString.lowercased()] = Entry(
            version: record.version, signature: record.signature
        )
        try secretStore.save(JSONEncoder().encode(all), for: Self.key)
    }

    private func entries() throws -> [String: Entry] {
        guard let data = try secretStore.data(for: Self.key) else { return [:] }
        return try JSONDecoder().decode([String: Entry].self, from: data)
    }
}
