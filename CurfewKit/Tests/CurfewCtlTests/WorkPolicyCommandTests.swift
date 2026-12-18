@testable import curfew_ctl
import CurfewKit
import Foundation
import Testing

struct WorkPolicyCommandTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func withStores(
        _ body: (BrowserIntegrationSettingsStore, BrowserNativeStore) throws -> Void
    ) throws {
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("work-policy-\(UUID().uuidString)", isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        try body(
            BrowserIntegrationSettingsStore(defaults: defaults),
            BrowserNativeStore(directory: directory)
        )
    }

    private func task() -> DocketActiveWorkTask {
        DocketActiveWorkTask(
            id: "task-1", organizationID: "org-1", title: "Ship billing",
            description: nil, stateType: "started",
            workspace: .init(id: "ws-1", name: "Studio"),
            project: .init(id: "project-1", name: "Billing", summary: nil),
            labels: [],
            references: [.init(
                source: .taskAttachment, title: "Spec",
                url: "https://docs.example.com/billing/spec"
            )]
        )
    }

    @Test("Work policy reports saved browser mappings when no browser is connected")
    func savedMappingsOnly() throws {
        try withStores { settingsStore, nativeStore in
            var settings = BrowserIntegrationSettings()
            try settings.addMapping(
                selector: .project("project-1"),
                destination: "https://github.com/acme/billing",
                scopeKind: .pathPrefix,
                id: "map-1"
            )
            settingsStore.save(settings)

            let object = try WorkPolicyCommand.object(
                settingsStore: settingsStore, nativeStore: nativeStore, now: now
            )
            #expect(object["enforcement_enabled"] as? Bool == false)
            #expect(object["setup_complete"] as? Bool == false)
            #expect(object["active"] is NSNull)
            let mappings = try #require(object["mappings"] as? [[String: Any]])
            #expect(mappings.first?["id"] as? String == "map-1")
            #expect(mappings.first?["selector"] as? [String: String] == [
                "kind": "project", "id": "project-1"
            ])
            let scope = try #require(mappings.first?["scope"] as? [String: String])
            #expect(scope["kind"] == "path_prefix")
            #expect(scope["origin"] == "https://github.com")
            #expect(scope["path"] == "/acme/billing")
        }
    }

    @Test("Work policy reports the live task, allowed scopes and grants from the reducer")
    func livePolicy() throws {
        try withStores { settingsStore, nativeStore in
            var reducer = try BrowserWorkSessionReducer(
                docketWebOrigin: #require(URL(string: "https://docket.example.com")),
                mappings: []
            )
            reducer.observe(
                DocketActiveWork(
                    observedAt: now, tracking: .running, recordID: "r-1", task: task()
                ),
                receivedAt: now
            )
            let destination = try NormalizedHTTPDestination("https://news.example.com/a")
            try reducer.grant(
                BrowserDestinationScope.validatedOrigin("https://news.example.com"),
                for: destination,
                at: now
            )
            try nativeStore.activate()
            try nativeStore.writePolicy(reducer.policy(at: now), at: now)

            let object = try WorkPolicyCommand.object(
                settingsStore: settingsStore, nativeStore: nativeStore, now: now
            )
            let active = try #require(object["active"] as? [String: Any])
            #expect(active["task"] as? [String: String] == [
                "id": "task-1",
                "title": "Ship billing"
            ])
            #expect(active["tracking"] as? String == "running")
            let scopes = try #require(active["allowed"] as? [[String: String]])
            #expect(scopes.contains { $0["origin"] == "https://docket.example.com" })
            #expect(scopes.contains { $0["path"] == "/billing/spec" })
            let grants = try #require(active["grants"] as? [[String: Any]])
            #expect(grants.count == 1)
            #expect(grants.first?["expires_at"] as? String == "2027-01-15T08:30:00Z")

            let text = try WorkPolicyCommand.formatPlain(
                settingsStore: settingsStore, nativeStore: nativeStore, now: now
            )
            #expect(text.contains("Browser enforcement: off"))
            #expect(text.contains("Current task: Ship billing (running)"))
            #expect(text.contains("https://news.example.com"))
        }
    }
}
