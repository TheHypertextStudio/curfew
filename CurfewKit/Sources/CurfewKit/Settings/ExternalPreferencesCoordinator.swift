import Foundation

/// Signals between external writers (such as `curfew-ctl`) and the running
/// `Curfew` app that non-schedule preferences changed on disk.
public struct ExternalPreferencesCoordinator: Sendable {
    public let fileURL: URL

    public init(fileURL: URL = SharedPaths.externalPreferencesStamp) {
        self.fileURL = fileURL
    }

    /// Returns the latest stamp token written by an external writer, or `nil`
    /// when no stamp exists yet.
    public func currentToken() -> String? {
        guard let data = try? BoundedRegularFileReader.read(fileURL, maximumBytes: 128),
              let raw = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Writes a fresh stamp token so the running app adopts external edits on
    /// its next tick.
    public func markChanged() throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(UUID().uuidString.utf8).write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: fileURL.path
        )
    }
}
