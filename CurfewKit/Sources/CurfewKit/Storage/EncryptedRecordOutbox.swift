import Foundation

/// Durable ordered storage for already-encrypted records from one enrolled writer.
/// Every publisher for that writer must use the same outbox and counter.
public final class EncryptedRecordOutbox {
    public struct Entry: Codable, Equatable {
        public let recordID: UUID
        public let counter: Int
        public let encryptedRecord: Data
    }

    public enum OutboxError: Error, Equatable {
        case invalidData
        case wrongWriter
        case outOfOrder
        case pendingRecord
    }

    private struct State: Codable {
        var writerDeviceID: UUID
        var lastCounter: Int
        var entries: [Entry]
        var versions: [String: Int]?
    }

    private static let maximumFileBytes = 2_097_152
    private static let maximumRecordBytes = 131_072
    private static let maximumEntries = 100
    private static let maximumCounter = 9_007_199_254_740_991
    private let url: URL
    public let writerDeviceID: UUID

    public init(url: URL, writerDeviceID: UUID) {
        self.url = url
        self.writerDeviceID = writerDeviceID
    }

    public func pending() throws -> [Entry] {
        try MCPRequestQueue.withExclusiveLock(at: url) { try read().entries }
    }

    /// Remains true after acknowledgement so an immutable offer cannot be issued twice.
    public func hasVersionedRecord(_ recordID: UUID) throws -> Bool {
        try MCPRequestQueue.withExclusiveLock(at: url) {
            try read().versions?[recordID.uuidString.lowercased()] != nil
        }
    }

    /// `seal` must return the full signed wire record using the supplied writer counter.
    public func enqueue(recordID: UUID, seal: (Int) throws -> Data) throws -> Entry {
        try MCPRequestQueue.withExclusiveLock(at: url) {
            var state = try read()
            if let existing = state.entries
                .first(where: { $0.recordID == recordID }) {
                return existing
            }
            guard state.versions?[recordID.uuidString.lowercased()] == nil,
                  state.entries.count < Self.maximumEntries, state.lastCounter < Self.maximumCounter
            else { throw OutboxError.invalidData }
            let counter = state.lastCounter + 1
            let data = try seal(counter)
            guard !data.isEmpty,
                  data.count <= Self.maximumRecordBytes else { throw OutboxError.invalidData }
            let entry = Entry(recordID: recordID, counter: counter, encryptedRecord: data)
            state.lastCounter = counter
            state.entries.append(entry)
            try write(state)
            return entry
        }
    }

    /// Keep one coordinator record per logical condition while retaining retry ordering.
    public func enqueueVersioned(
        recordID: UUID, newRecordOnly: Bool = false, reusePending: Bool = true,
        seal: (Int, Int) throws -> Data
    ) throws -> Entry {
        try MCPRequestQueue.withExclusiveLock(at: url) {
            var state = try read()
            let key = recordID.uuidString.lowercased()
            var versions = state.versions ?? [:]
            guard !newRecordOnly || versions[key] == nil else { throw OutboxError.invalidData }
            if let existing = state.entries.first(where: { $0.recordID == recordID }) {
                guard versions[key] != nil else { throw OutboxError.invalidData }
                guard reusePending else { throw OutboxError.pendingRecord }
                return existing
            }
            let previous = versions[key] ?? 0
            guard state.entries.count < Self.maximumEntries,
                  state.lastCounter < Self.maximumCounter,
                  previous < Self.maximumCounter,
                  versions.count < 2000 || versions[key] != nil
            else { throw OutboxError.invalidData }
            let counter = state.lastCounter + 1
            let version = previous + 1
            let data = try seal(counter, version)
            guard !data.isEmpty, data.count <= Self.maximumRecordBytes
            else { throw OutboxError.invalidData }
            let entry = Entry(recordID: recordID, counter: counter, encryptedRecord: data)
            versions[key] = version
            state.versions = versions
            state.lastCounter = counter
            state.entries.append(entry)
            try write(state)
            return entry
        }
    }

    /// Call only after verifying coordinator acceptance of this exact record.
    public func acknowledge(_ entry: Entry) throws {
        try MCPRequestQueue.withExclusiveLock(at: url) {
            var state = try read()
            guard state.entries.first == entry else { throw OutboxError.outOfOrder }
            state.entries.removeFirst()
            try write(state)
        }
    }

    /// Lets a record the coordinator refused be offered again later, under a
    /// new counter. The queued entry stays until it is acknowledged.
    public func forgetVersion(of recordID: UUID) throws {
        try MCPRequestQueue.withExclusiveLock(at: url) {
            var state = try read()
            state.versions?[recordID.uuidString.lowercased()] = nil
            try write(state)
        }
    }

    private func read() throws -> State {
        guard let data = try BoundedRegularFileReader.read(url, maximumBytes: Self.maximumFileBytes)
        else { return State(
            writerDeviceID: writerDeviceID,
            lastCounter: 0,
            entries: [],
            versions: nil
        ) }
        let state = try JSONDecoder().decode(State.self, from: data)
        guard state.writerDeviceID == writerDeviceID else { throw OutboxError.wrongWriter }
        guard (0 ... Self.maximumCounter).contains(state.lastCounter),
              state.entries.count <= Self.maximumEntries,
              (state.versions?.count ?? 0) <= 2000,
              state.versions?.allSatisfy({ key, version in
                  UUID(uuidString: key)?.uuidString.lowercased() == key &&
                      version > 0 && version <= state.lastCounter
              }) ?? true,
              Set(state.entries.map(\.recordID)).count == state.entries.count,
              state.entries.allSatisfy({
                  $0.counter > 0 && $0.counter <= state.lastCounter &&
                      !$0.encryptedRecord.isEmpty && $0.encryptedRecord.count <= Self
                      .maximumRecordBytes
              }),
              zip(state.entries, state.entries.dropFirst()).allSatisfy({ $0.counter < $1.counter })
        else { throw OutboxError.invalidData }
        return state
    }

    private func write(_ state: State) throws {
        let data = try JSONEncoder().encode(state)
        guard data.count <= Self.maximumFileBytes else { throw OutboxError.invalidData }
        try BreakGlassPrivateFileWriter.write(data, to: url, replaceExisting: true)
    }
}
