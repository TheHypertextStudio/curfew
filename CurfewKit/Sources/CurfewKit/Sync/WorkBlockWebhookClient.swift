import Foundation

/// One verified webhook delivery returned by Curfew Sync's
/// `GET /sync/work-block-webhooks/events` endpoint.
public nonisolated struct WorkBlockWebhookEventEnvelope: Equatable, Sendable {
    public let deliveryId: String
    public let provider: String
    public let sentAt: String
    public let receivedAt: Int64
    public let event: WorkBlockProviderEvent

    public init(
        deliveryId: String,
        provider: String,
        sentAt: String,
        receivedAt: Int64,
        event: WorkBlockProviderEvent
    ) {
        self.deliveryId = deliveryId
        self.provider = provider
        self.sentAt = sentAt
        self.receivedAt = receivedAt
        self.event = event
    }

    static func decode(from object: [String: Any]) -> Self? {
        guard let deliveryId = object["deliveryId"] as? String, !deliveryId.isEmpty,
              let provider = object["provider"] as? String,
              WorkBlockProviderEvent.isValidProviderID(provider),
              let sentAt = object["sentAt"] as? String,
              let receivedAt = (object["receivedAt"] as? NSNumber)?.int64Value,
              let rawEvent = object["event"],
              JSONSerialization.isValidJSONObject(rawEvent),
              let eventData = try? JSONSerialization.data(withJSONObject: rawEvent),
              let event = try? WorkBlockProviderEvent.decodeWire(eventData),
              event.provider == provider
        else { return nil }
        return Self(
            deliveryId: deliveryId,
            provider: provider,
            sentAt: sentAt,
            receivedAt: receivedAt,
            event: event
        )
    }
}

/// Decodes webhook poll responses, tracks the last seen `receivedAt` cursor,
/// and drops duplicate or malformed deliveries before they reach the engine.
public nonisolated struct WorkBlockWebhookBatchState: Equatable, Sendable {
    public static let maxRememberedDeliveries = 512

    public private(set) var cursor: Int64
    private var seenOrder: [String]
    private var seenSet: Set<String>

    public init(cursor: Int64 = 0, seenDeliveryIds: [String] = []) {
        self.cursor = max(0, cursor)
        var order: [String] = []
        var seen: Set<String> = []
        for id in seenDeliveryIds where !id.isEmpty && seen.insert(id).inserted {
            order.append(id)
        }
        if order.count > Self.maxRememberedDeliveries {
            let overflow = order.count - Self.maxRememberedDeliveries
            for dropped in order.prefix(overflow) { seen.remove(dropped) }
            order.removeFirst(overflow)
        }
        self.seenOrder = order
        self.seenSet = seen
    }

    public static func decodeEvents(from data: Data) throws -> [WorkBlockWebhookEventEnvelope] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawEvents = root["events"] as? [Any]
        else {
            throw WorkBlockWebhookClientError.malformedResponse
        }
        return rawEvents.compactMap { entry in
            guard let object = entry as? [String: Any] else { return nil }
            return WorkBlockWebhookEventEnvelope.decode(from: object)
        }
    }

    /// Filters a poll response to unseen deliveries and advances the cursor.
    public mutating func accept(_ data: Data) throws -> [WorkBlockWebhookEventEnvelope] {
        let envelopes = try Self.decodeEvents(from: data)
            .sorted { ($0.receivedAt, $0.deliveryId) < ($1.receivedAt, $1.deliveryId) }
        var fresh: [WorkBlockWebhookEventEnvelope] = []
        for envelope in envelopes {
            if envelope.receivedAt > cursor { cursor = envelope.receivedAt }
            guard seenSet.insert(envelope.deliveryId).inserted else { continue }
            seenOrder.append(envelope.deliveryId)
            fresh.append(envelope)
        }
        if seenOrder.count > Self.maxRememberedDeliveries {
            let overflow = seenOrder.count - Self.maxRememberedDeliveries
            for dropped in seenOrder.prefix(overflow) { seenSet.remove(dropped) }
            seenOrder.removeFirst(overflow)
        }
        return fresh
    }
}

public nonisolated enum WorkBlockWebhookClientError: Error, Equatable, Sendable {
    case malformedResponse
}

/// Persists the webhook poll cursor across app restarts and serializes polls.
public actor WorkBlockWebhookPoller {
    public static let eventsPath = "/sync/work-block-webhooks/events"

    private let cursorURL: URL?
    private var state: WorkBlockWebhookBatchState

    public init(cursorURL: URL? = nil) {
        self.cursorURL = cursorURL
        if let cursorURL,
           let data = try? Data(contentsOf: cursorURL),
           let saved = try? JSONDecoder().decode(PersistedWebhookCursor.self, from: data) {
            self.state = WorkBlockWebhookBatchState(
                cursor: saved.cursor,
                seenDeliveryIds: saved.seenDeliveryIds
            )
        } else {
            self.state = WorkBlockWebhookBatchState()
        }
    }

    public func currentQueryItems() -> [URLQueryItem] {
        [URLQueryItem(name: "since", value: String(state.cursor))]
    }

    public func ingest(_ data: Data) -> [WorkBlockProviderEvent] {
        guard let fresh = try? state.accept(data) else { return [] }
        persist()
        return fresh.map(\.event)
    }

    private func persist() {
        guard let cursorURL else { return }
        let payload = PersistedWebhookCursor(cursor: state.cursor, seenDeliveryIds: [])
        guard let encoded = try? JSONEncoder().encode(payload) else { return }
        try? FileManager.default.createDirectory(
            at: cursorURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? encoded.write(to: cursorURL, options: .atomic)
    }
}

private struct PersistedWebhookCursor: Codable {
    let cursor: Int64
    let seenDeliveryIds: [String]
}
