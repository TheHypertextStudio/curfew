@testable import CurfewKit
import Foundation
import XCTest

final class WorkBlockWebhookClientTests: XCTestCase {
    private func makePayload(_ entries: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["events": entries])
    }

    private func sampleEntry(
        deliveryId: String,
        provider: String = "com.example.timer",
        receivedAt: Int64 = 1000,
        eventProvider: String? = nil,
        type: String = "started"
    ) -> [String: Any] {
        let actualProvider = eventProvider ?? provider
        return [
            "deliveryId": deliveryId,
            "provider": provider,
            "sentAt": "2026-12-20T18:00:00Z",
            "receivedAt": receivedAt,
            "event": [
                "schemaVersion": "work-block-provider/1",
                "type": type,
                "provider": actualProvider,
                "observedAt": "2026-12-20T18:00:00Z",
                "key": "block-1",
                "start": "2026-12-20T18:00:00Z",
                "context": ["title": "Ship Curfew"]
            ]
        ]
    }

    func testAcceptsValidDeliveriesAdvancesCursorAndDeduplicates() throws {
        var state = WorkBlockWebhookBatchState()
        let first = try makePayload([
            sampleEntry(deliveryId: "d-1", receivedAt: 1000),
            sampleEntry(deliveryId: "d-2", receivedAt: 2000)
        ])
        let accepted = try state.accept(first)
        XCTAssertEqual(accepted.map(\.deliveryId), ["d-1", "d-2"])
        XCTAssertEqual(state.cursor, 2000)

        let duplicate = try makePayload([
            sampleEntry(deliveryId: "d-2", receivedAt: 2000),
            sampleEntry(deliveryId: "d-3", receivedAt: 3000)
        ])
        let next = try state.accept(duplicate)
        XCTAssertEqual(next.map(\.deliveryId), ["d-3"])
        XCTAssertEqual(state.cursor, 3000)
    }

    func testDropsSpoofedProviderAndMalformedEvents() throws {
        var state = WorkBlockWebhookBatchState()
        let payload = try makePayload([
            sampleEntry(deliveryId: "spoofed", provider: "a.one", eventProvider: "b.two"),
            ["deliveryId": "broken", "provider": "a.one", "receivedAt": 100],
            sampleEntry(deliveryId: "valid", provider: "a.one", receivedAt: 500)
        ])
        let accepted = try state.accept(payload)
        XCTAssertEqual(accepted.map(\.deliveryId), ["valid"])
        XCTAssertEqual(state.cursor, 500)
    }

    func testPollerPersistsCursorAndFeedsWorkBlockEngine() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-webhook-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cursorURL = tempDir.appendingPathComponent("webhook-cursor.json")

        let poller = WorkBlockWebhookPoller(cursorURL: cursorURL)
        let payload = try makePayload([sampleEntry(deliveryId: "d-1", receivedAt: 4200)])
        let events = await poller.ingest(payload)
        XCTAssertEqual(events.count, 1)

        let reloaded = WorkBlockWebhookPoller(cursorURL: cursorURL)
        let query = await reloaded.currentQueryItems()
        XCTAssertEqual(query.first?.name, "since")
        XCTAssertEqual(query.first?.value, "4200")
    }
}
