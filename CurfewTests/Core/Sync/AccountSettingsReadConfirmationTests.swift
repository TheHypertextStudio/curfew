@testable import Curfew
import Foundation
import XCTest

@MainActor
extension NativeAccountSyncTransportTests {
    func testSettingsReadWithNoRecordsConfirmsTheRead() async throws {
        let fixture = try makeFixture(accessToken: "resource-bound-access-token")
        NativeTransportURLProtocol.handler = { try Self.pollingResponse(for: $0) }
        defer { NativeTransportURLProtocol.handler = nil }
        let transport = makeTransport(secrets: fixture.secrets)
        var confirmed: [Date] = []
        transport.onEncryptedSettingsRead = { confirmed.append($0) }

        await transport.pollOnce(deviceID: fixture.deviceID)

        XCTAssertEqual(confirmed.count, 1)
    }
}
