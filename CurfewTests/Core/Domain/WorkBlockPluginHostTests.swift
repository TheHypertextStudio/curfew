@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

@MainActor
struct WorkBlockPluginHostTests {
    private func pluginFolder(command: String, arguments: [String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("plugins-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("plan-my-day", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "schemaVersion": "work-block-plugin/1", "id": "plan-my-day", "name": "Plan my day",
            "kind": "script", "command": command, "arguments": arguments
        ]
        try JSONSerialization.data(withJSONObject: manifest)
            .write(to: folder.appendingPathComponent("plugin.json"))
        return root
    }

    @Test func aScriptPluginStartsABlockFromItsOutput() async throws {
        // swiftlint:disable:next line_length
        let event = #"{"schemaVersion":"work-block-provider/1","type":"started","provider":"plan-my-day","observedAt":"2027-01-15T08:00:00Z","key":"k","start":"2027-01-15T08:00:00Z","context":{"title":"Write","details":"Section 2"}}"#
        let root = try pluginFolder(
            command: "/bin/sh",
            arguments: ["-c", "printf '%s\\n' '\(event)'; sleep 30"]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        var applied: [WorkBlockProviderEvent] = []
        let host = WorkBlockPluginHost(directory: root) { event in
            applied.append(event)
            return true
        }
        host.start()
        defer { host.stop() }
        for _ in 0 ..< 100 where applied.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(applied.map(\.engineKey) == ["plan-my-day/k"])
        #expect(applied.first?.context?.details == "Section 2")
    }

    @Test func aPluginCannotSpeakForAnotherProvider() async throws {
        // swiftlint:disable:next line_length
        let event = #"{"schemaVersion":"work-block-provider/1","type":"ended","provider":"docket","observedAt":"2027-01-15T08:00:00Z","key":"k"}"#
        let root = try pluginFolder(
            command: "/bin/sh",
            arguments: ["-c", "printf '%s\\n' '\(event)'; sleep 30"]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        var applied = 0
        let host = WorkBlockPluginHost(directory: root) { _ in
            applied += 1
            return true
        }
        host.start()
        defer { host.stop() }
        try await Task.sleep(for: .milliseconds(800))
        #expect(applied == 0)
    }

    @Test func coordinatorAppliesProviderEventsWithTheMatchingProfile() throws {
        let store = WorkBlockStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("work-blocks-\(UUID().uuidString)", isDirectory: true)
        )
        let coordinator = WorkBlockCoordinator(store: store)
        coordinator.saveProfile(WorkBlockProfile(
            name: "Snorkel",
            allowList: .init(applicationBundleIDs: ["com.apple.dt.Xcode"])
        ))
        let now = Date()
        let applied = coordinator.applyProviderEvent(WorkBlockProviderEvent(
            kind: .started, provider: "timer", observedAt: now, key: "a", start: now,
            plannedEnd: now.addingTimeInterval(600),
            context: WorkBlockContext(title: "Snorkel labels")
        ))
        #expect(applied)
        let policy = try #require(coordinator.currentPolicy(at: now.addingTimeInterval(1)))
        #expect(policy.allowList.applicationBundleIDs == ["com.apple.dt.Xcode"])
    }
}
