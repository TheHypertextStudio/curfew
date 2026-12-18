import Foundation

/// Saved allow-list profiles and the running ``WorkBlockEngine`` state, kept as
/// two small JSON files so a relaunch restores a block before any UI appears.
public nonisolated struct WorkBlockStore: Sendable {
    public let directory: URL

    public init(
        directory: URL = SharedPaths.applicationSupport
            .appendingPathComponent("WorkBlocks", isDirectory: true)
    ) {
        self.directory = directory
    }

    private var profilesURL: URL {
        directory.appendingPathComponent("profiles.json")
    }

    private var engineURL: URL {
        directory.appendingPathComponent("engine.json")
    }

    public func loadProfiles() -> [WorkBlockProfile] {
        read([WorkBlockProfile].self, from: profilesURL) ?? []
    }

    public func saveProfiles(_ profiles: [WorkBlockProfile]) throws {
        try write(profiles, to: profilesURL)
    }

    /// An unreadable engine file yields an empty engine: a corrupt file must
    /// not crash the app, and the sources re-report any block on their next poll.
    public func loadEngine() -> WorkBlockEngine {
        read(WorkBlockEngine.self, from: engineURL) ?? WorkBlockEngine()
    }

    public func saveEngine(_ engine: WorkBlockEngine) throws {
        try write(engine, to: engineURL)
    }

    private func read<Value: Decodable>(_: Value.Type, from url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    private func write(_ value: some Encodable, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(value).write(to: url, options: [.atomic])
    }
}
