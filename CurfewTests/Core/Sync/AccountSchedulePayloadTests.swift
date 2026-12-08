@testable import Curfew
import CurfewKit
import CurfewProtocols
import Foundation
import XCTest

final class AccountSchedulePayloadTests: XCTestCase {
    func testSharedVectorMapsEveryModeAndRetainedField() throws {
        let schedule = try AccountSettingsSchedulePayload.schedule(
            from: vector("accountScheduleV1")
        )

        XCTAssertEqual(schedule, Self.expectedVectorSchedule)
    }

    func testSharedUnknownExceptionVectorIsRejected() throws {
        XCTAssertThrowsError(try AccountSettingsSchedulePayload.schedule(
            from: vector("accountScheduleUnknownException")
        ))
    }

    func testSharedSignedRecordVectorOpensToTheSchedule() throws {
        let fixture = try vectorObject()
        let recordData = try JSONSerialization.data(
            withJSONObject: XCTUnwrap(fixture["record"])
        )
        let wire = try CurfewProtocols.EncryptedRecord(data: recordData)
        let record = try AccountEncryptedRecord.fromWire(wire)
        let jwk = try XCTUnwrap(fixture["signingPublicKeyJwk"] as? [String: String])
        let rootKey = try XCTUnwrap(Self.base64URL(XCTUnwrap(fixture["rootKey"] as? String)))

        let plaintext = try AccountRecordCrypto().openPlaintext(
            record,
            accountRootKey: rootKey,
            signingPublicKey: Curfew.AccountPublicKeyJWK(
                xCoordinate: XCTUnwrap(jwk["x"]), yCoordinate: XCTUnwrap(jwk["y"])
            )
        )

        XCTAssertEqual(
            String(data: plaintext, encoding: .utf8),
            fixture["plaintextCanonical"] as? String
        )
        XCTAssertEqual(
            try AccountSettingsSchedulePayload.schedule(from: plaintext),
            Self.expectedVectorSchedule
        )
    }

    func testExplicitNullOptionalFieldsAreAccepted() throws {
        let schedule = try AccountSettingsSchedulePayload.schedule(from: payload(
            mondayOverrides: ["hoursLimitMinutes": NSNull(), "exception": NSNull()]
        ))

        XCTAssertEqual(schedule.rule(for: .monday).hoursLimitMinutes, nil)
        XCTAssertEqual(schedule.rule(for: .monday).exception, nil)
    }

    func testOutOfContractValuesFailClosed() throws {
        let invalid: [[String: Any]] = [
            ["hoursLimitMinutes": 0],
            ["hoursLimitMinutes": 1441],
            ["lockTime": "24:00"],
            ["lockTime": "7:00"],
            ["unlockTime": "05:60"],
            ["mode": "unknown"],
            ["exception": ["label": "Holiday"]],
            ["deviceId": "device"],
            ["isDayOff": 1]
        ]
        for overrides in invalid {
            XCTAssertThrowsError(
                try AccountSettingsSchedulePayload
                    .schedule(from: payload(mondayOverrides: overrides)),
                "\(overrides) must be rejected"
            )
        }
        XCTAssertThrowsError(try AccountSettingsSchedulePayload.schedule(
            from: payload(topLevelOverrides: ["schemaVersion": 2])
        ))
        XCTAssertThrowsError(try AccountSettingsSchedulePayload.schedule(
            from: payload(topLevelOverrides: ["deviceId": "device"])
        ))
    }

    private static let expectedVectorSchedule: WeeklySchedule = {
        func day(
            _ mode: CurfewMode = .time, limit: Int? = nil, dayOff: Bool = false,
            exception: DayRuleException? = nil
        ) -> DayRule {
            DayRule(
                isDayOff: dayOff, lockMinutes: 22 * 60, unlockMinutes: 5 * 60,
                mode: mode, hoursLimitMinutes: limit, exception: exception
            )
        }
        return WeeklySchedule(rules: [
            .monday: day(),
            .tuesday: day(.hours, limit: 480),
            .wednesday: day(.combined, limit: 600),
            .thursday: day(.hours),
            .friday: day(limit: 720),
            .saturday: day(dayOff: true, exception: DayRuleException()),
            .sunday: day()
        ])
    }()

    private static func base64URL(_ text: String) -> Data? {
        var base64 = text.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64)
    }

    private func vectorObject() throws -> [String: Any] {
        try XCTUnwrap(
            JSONSerialization.jsonObject(with: AccountScheduleProtocolVectors.json)
                as? [String: Any]
        )
    }

    private func vector(_ name: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: XCTUnwrap(vectorObject()[name]))
    }

    private func payload(
        mondayOverrides: [String: Any] = [:],
        topLevelOverrides: [String: Any] = [:]
    ) throws -> Data {
        var object = try XCTUnwrap(vectorObject()["accountScheduleV1"] as? [String: Any])
        var days = try XCTUnwrap(object["days"] as? [String: Any])
        var monday = try XCTUnwrap(days["monday"] as? [String: Any])
        monday.merge(mondayOverrides) { $1 }
        days["monday"] = monday
        object["days"] = days
        object.merge(topLevelOverrides) { $1 }
        return try JSONSerialization.data(withJSONObject: object)
    }
}
