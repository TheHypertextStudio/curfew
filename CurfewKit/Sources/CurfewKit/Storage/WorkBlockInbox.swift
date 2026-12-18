import Foundation

/// Carries start requests from `curfew-ctl` and `curfew-mcp` to the app, and
/// each outcome back. The app owns the engine, so the command-line tools never
/// write it themselves; they drop a request here and wait briefly for the answer.
public nonisolated struct WorkBlockInbox: Sendable {
    public enum Outcome: Codable, Equatable, Sendable {
        case success(WorkBlockStartResult)
        case failure(WorkBlockStartError)
    }

    public let directory: URL

    public init(
        directory: URL = SharedPaths.applicationSupport
            .appendingPathComponent("WorkBlocks/Inbox", isDirectory: true)
    ) {
        self.directory = directory
    }

    public func submit(_ request: WorkBlockStartRequest) throws {
        try prepare()
        try encoder.encode(request).write(to: requestURL(request.id), options: [.atomic])
    }

    /// Requests not answered yet, oldest first.
    public func pending() -> [WorkBlockStartRequest] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasSuffix(".request.json") }
            .compactMap { try? JSONDecoder().decode(
                WorkBlockStartRequest.self,
                from: Data(contentsOf: directory.appendingPathComponent($0))
            ) }
            .sorted { $0.until < $1.until }
    }

    public func complete(_ id: UUID, with outcome: Outcome) {
        try? encoder.encode(outcome).write(to: outcomeURL(id), options: [.atomic])
        try? FileManager.default.removeItem(at: requestURL(id))
    }

    public func outcome(for id: UUID) -> Outcome? {
        guard let data = try? Data(contentsOf: outcomeURL(id)) else { return nil }
        return try? JSONDecoder().decode(Outcome.self, from: data)
    }

    /// Waits up to `timeout` for the app to answer, then removes the answer.
    /// `nil` means the app has not picked the request up yet; it stays queued.
    public func waitForOutcome(of id: UUID, timeout: TimeInterval) -> Outcome? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let outcome = outcome(for: id) {
                try? FileManager.default.removeItem(at: outcomeURL(id))
                return outcome
            }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < deadline
        return nil
    }

    private var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private func prepare() throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    private func requestURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).request.json")
    }

    private func outcomeURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).outcome.json")
    }
}
