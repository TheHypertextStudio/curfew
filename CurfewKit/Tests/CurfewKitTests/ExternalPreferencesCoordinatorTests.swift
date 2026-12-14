@testable import CurfewKit
import Foundation
import Testing

struct ExternalPreferencesCoordinatorTests {
    @Test("Missing stamp returns nil without creating files")
    func missingStamp() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ext-pref-missing-\(UUID().uuidString)")
        let url = directory.appendingPathComponent("external-preferences.stamp")
        let coordinator = ExternalPreferencesCoordinator(fileURL: url)
        #expect(coordinator.currentToken() == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test("Marking changes writes distinct tokens with 0600 permissions")
    func markChangedWritesUniqueTokens() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ext-pref-stamp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("external-preferences.stamp")
        let coordinator = ExternalPreferencesCoordinator(fileURL: url)

        try coordinator.markChanged()
        let first = try #require(coordinator.currentToken())
        #expect(!first.isEmpty)
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)

        try coordinator.markChanged()
        let second = try #require(coordinator.currentToken())
        #expect(second != first)
    }
}
