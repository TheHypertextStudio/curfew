import Foundation

/// One audit record, before serialization.
///
/// `hash` is absent here on purpose: it is derived from the serialized bytes
/// of everything else, so only ``AuditLineEncoder`` can produce it.
public struct AuditRecord: Equatable, Sendable {
    /// Stream the record will be written to.
    public var stream: AuditStream

    /// Moment the event happened, serialized as ISO-8601 with an explicit
    /// UTC offset and millisecond precision.
    public var timestamp: Date

    /// Monotonic per-stream counter, assigned by the writer at append time.
    /// `0` on a record that has not been appended yet.
    public var sequence: Int

    /// Origin of the action.
    public var actor: AuditActor

    /// What happened.
    public var event: AuditEventType

    /// Prior state, for transitions. `nil` for point events.
    public var from: String?

    /// New state, for transitions. `nil` for point events. Serialized under
    /// the `to` key.
    public var toState: String?

    /// Event-specific payload. Keys are serialized in sorted order.
    public var detail: [String: AuditValue]

    /// Creates a record. `sequence` is filled in by the writer.
    public init(
        stream: AuditStream,
        timestamp: Date,
        sequence: Int = 0,
        actor: AuditActor,
        event: AuditEventType,
        from: String? = nil,
        to toState: String? = nil,
        detail: [String: AuditValue] = [:]
    ) {
        self.stream = stream
        self.timestamp = timestamp
        self.sequence = sequence
        self.actor = actor
        self.event = event
        self.from = from
        self.toState = toState
        self.detail = detail
    }
}
