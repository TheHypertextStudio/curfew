@testable import Curfew
@testable import CurfewKit
import CurfewProtocols
import Foundation
import Testing

/// What one early unlock says once it is written in the shared format.
struct EarlyUnlockTests {
    private let deviceID = UUID(uuidString: "018f4f45-cafe-7f00-9a82-e47805fb4d35")!
    private let otherID = UUID(uuidString: "018f4f45-cafe-7f00-9a82-e47805fb4d36")!
    private let startsAt = Date(timeIntervalSince1970: 1_800_000_000.25)

    // MARK: - Reasons

    @Test("Typing stops at 500 characters and keeps the last one whole")
    func typedReasonStops() {
        let full = String(repeating: "a", count: 500)
        #expect(UnlockReason.limitTyped(full) == full)
        #expect(UnlockReason.limitTyped(full + "b") == full)
        let emoji = String(repeating: "🌙", count: 500)
        #expect(UnlockReason.limitTyped(emoji) == emoji)
        #expect(UnlockReason.limitTyped(emoji + "🌙") == emoji)
    }

    @Test("An old reason over the limit is not sent, and one at the limit is sent whole")
    func longReasonStaysHere() {
        let long = EarlyUnlock(event(reason: String(repeating: "a", count: 501)))
        #expect(UnlockRecordCodec.payload(from: long, deviceID: deviceID) == nil)
        let atLimit = String(repeating: "a", count: 500)
        let sent = UnlockRecordCodec.payload(
            from: EarlyUnlock(event(reason: "  \(atLimit)\n")), deviceID: deviceID
        )
        #expect(sent?.reason == atLimit)
    }

    @Test("A blank reason is not sent")
    func blankReason() {
        let blank = EarlyUnlock(event(reason: " \n"))
        #expect(UnlockRecordCodec.payload(from: blank, deviceID: deviceID) == nil)
    }

    // MARK: - This Mac's overrides

    @Test("An override on this Mac is a night lock opened by the device")
    func localOverride() throws {
        let record = try #require(UnlockRecordCodec.payload(
            from: EarlyUnlock(event(reason: "The deploy is failing.")), deviceID: deviceID
        ))
        #expect(record.kind == .lock)
        #expect(record.authorizedBy == .device)
        #expect(record.durationMinutes == 30)
        #expect(record.label == nil)
        #expect(record.startsAt == "2027-01-15T08:00:00Z")
        #expect(record.targetDeviceIDS == [deviceID.uuidString.lowercased()])
        let json = try #require(try record.jsonString())
        #expect(!json.contains("label"))
    }

    @Test("The same log entry always gets the same ID, and another entry gets another")
    func derivedID() throws {
        let entry = event(reason: "The deploy is failing.")
        let reloaded = try JSONDecoder().decode(
            OverrideEvent.self, from: JSONEncoder().encode(entry)
        )
        let id = EarlyUnlock(entry).id
        #expect(EarlyUnlock(reloaded).id == id)
        #expect(EarlyUnlock(event(reason: "Something else entirely.")).id != id)
        var later = entry
        later.timestamp += 1
        #expect(EarlyUnlock(later).id != id)
        // Written down so a change to the scheme, which would copy history twice, fails here.
        #expect(id.uuidString.lowercased() == "a3da95d0-010b-8ad8-9e99-9bdb0e3730d9")
    }

    // MARK: - Unlocks from the web or an assistant

    @Test(
        "A remote unlock keeps its ID, devices and authority, and only the first device records it"
    )
    func remoteOverride() throws {
        let remote = try AccountRemoteOverride(
            overrideID: #require(UUID(uuidString: "018f4f45-cafe-7f00-9a82-e47805fb4d99")),
            requestID: UUID(), targetDeviceIDs: [deviceID, otherID],
            reason: " Asked for from Claude. ", durationMinutes: 15, startsAt: startsAt,
            authorizedBy: .mcpUserApproval, status: .active
        )
        #expect(EarlyUnlock(remote, deviceID: otherID) == nil)
        let unlock = try #require(EarlyUnlock(remote, deviceID: deviceID))
        let record = try #require(UnlockRecordCodec.payload(from: unlock, deviceID: deviceID))
        #expect(record.id == "018f4f45-cafe-7f00-9a82-e47805fb4d99")
        #expect(record.authorizedBy == .mcpUserApproval)
        #expect(record.reason == "Asked for from Claude.")
        #expect(record.durationMinutes == 15)
        #expect(record.targetDeviceIDS == [deviceID, otherID].map { $0.uuidString.lowercased() })
    }

    // MARK: - The format

    @Test("A blank label is left out and a long one keeps its first 200 characters")
    func labels() {
        func label(_ text: String) -> String? {
            let unlock = EarlyUnlock(
                id: otherID, kind: .workBlock, reason: "Done early.", startsAt: startsAt,
                label: text
            )
            return UnlockRecordCodec.payload(from: unlock, deviceID: deviceID)?.label
        }
        #expect(label("  ") == nil)
        #expect(label(" Writing ") == "Writing")
        #expect(label(String(repeating: "b", count: 201)) == String(repeating: "b", count: 200))
    }

    @Test("A record reads back, whatever fraction of a second another app wrote")
    func readsBack() throws {
        for (text, fraction) in [("", 0), (".5", 0.5), (".250", 0.25), (".250000000", 0.25)] {
            let unlock = try #require(try decode(startsAt: "2027-01-15T08:00:00\(text)Z"))
            #expect(abs(unlock.startsAt.timeIntervalSince1970 - 1_800_000_000 - fraction) < 0.001)
            #expect(unlock.kind == .alarm)
            #expect(unlock.durationMinutes == nil)
        }
    }

    @Test("A record outside the shared format is refused")
    func refusesOthers() throws {
        #expect(try decode(startsAt: "2027-01-15T08:00:00+01:00") == nil)
        #expect(try decode(schemaVersion: 2) == nil)
        #expect(try decode(reason: " ") == nil)
        #expect(try decode(reason: String(repeating: "a", count: 501)) == nil)
        #expect(try decode(durationMinutes: 0) == nil)
        #expect(try decode(durationMinutes: 1441) == nil)
        #expect(try decode(targets: []) == nil)
        #expect(try decode(targets: [deviceID, deviceID]) == nil)
    }

    private func decode(
        schemaVersion: Int = 1, reason: String = "Awake.", durationMinutes: Int? = nil,
        startsAt: String = "2027-01-15T08:00:00Z", targets: [UUID]? = nil
    ) throws -> EarlyUnlock? {
        try UnlockRecordCodec.unlock(from: UnlockRecordV1(
            authorizedBy: .device, durationMinutes: durationMinutes,
            id: otherID.uuidString.lowercased(), kind: .alarm, label: nil, reason: reason,
            schemaVersion: schemaVersion, startsAt: startsAt,
            targetDeviceIDS: (targets ?? [deviceID]).map { $0.uuidString.lowercased() }
        ).jsonData())
    }

    private func event(reason: String) -> OverrideEvent {
        OverrideEvent(
            timestamp: startsAt, deviceName: "Mac", reason: reason, grantedDurationMinutes: 30
        )
    }
}
