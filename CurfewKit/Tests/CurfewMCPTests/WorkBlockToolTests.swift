@testable import curfew_mcp
import CurfewKit
import CurfewProtocols
import Foundation
import Testing

struct WorkBlockToolTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func tool(_ inbox: WorkBlockInbox) -> MCPTool {
        makeStartWorkBlockTool(
            inbox: inbox,
            profiles: { [WorkBlockProfile(name: "Snorkel")] },
            now: { now },
            wait: 0
        )
    }

    private func inbox() -> WorkBlockInbox {
        WorkBlockInbox(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("block-mcp-\(UUID().uuidString)", isDirectory: true)
        )
    }

    @Test func theToolMatchesThePublishedContract() throws {
        let listed = try #require(MCPTool.all.first { $0.name == "curfew_start_work_block" })
        let properties = try #require(listed.inputSchema["properties"] as? [String: Any])
        #expect(Set(properties.keys) == ["profile", "until"])
        #expect(listed.inputSchema["required"] as? [String] == ["profile", "until"])
        #expect(!MCPTool.all
            .contains { $0.name.contains("end_work_block") || $0.name.contains("stop_work_block") })

        let published = CurfewProtocols.WorkBlockStartRequest(
            profile: "Snorkel", schemaVersion: .workBlockStart1, until: "2027-01-15T08:00:00Z"
        )
        let wire = try JSONEncoder().encode(published)
        let local = try CurfewKit.WorkBlockStartRequest.decodeWire(wire, source: .mcp)
        #expect(local.profile == published.profile)
        #expect(ISO8601DateFormatter().string(from: local.until) == published.until)
    }

    @Test func aCallQueuesTheBlockForTheApp() throws {
        let inbox = inbox()
        let until = ISO8601DateFormatter().string(from: now.addingTimeInterval(3600))
        let content = try tool(inbox).call(["profile": "Snorkel", "until": until])
        #expect((content.first?["text"] as? String)?.contains("queued") == true)
        let queued = try #require(inbox.pending().first)
        #expect(queued.source == .mcp)
        #expect(queued.profile == "Snorkel")
    }

    @Test func endingOrUnknownInputIsRefused() {
        let inbox = inbox()
        let until = ISO8601DateFormatter().string(from: now.addingTimeInterval(3600))
        for arguments: [String: Any] in [
            ["profile": "Snorkel", "until": until, "action": "end"],
            ["profile": "Nope", "until": until],
            ["profile": "Snorkel", "until": "in an hour"],
            [
                "profile": "Snorkel",
                "until": ISO8601DateFormatter().string(from: now.addingTimeInterval(-60))
            ]
        ] {
            #expect(throws: MCPToolError.self) { try tool(inbox).call(arguments) }
        }
        #expect(inbox.pending().isEmpty)
    }
}
