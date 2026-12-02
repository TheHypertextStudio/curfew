@testable import CurfewKit
import Foundation
import Testing

struct MCPRequestQueueTests {
    @Test("pruneResolved does not rewrite queue file when nothing is removed")
    func pruneSkipsRewriteWhenUnchanged() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-mcp-queue-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let queueURL = dir.appendingPathComponent("queue.json")
        let pending = MCPPendingRequest(
            id: UUID(),
            tool: .requestExtension,
            argumentsJSON: #"{"reason":"testing"}"#,
            requestedAt: Date(timeIntervalSince1970: 2_000_000)
        )
        try MCPRequestQueue.append(pending, to: queueURL)

        let beforeAttrs = try FileManager.default.attributesOfItem(atPath: queueURL.path)
        let beforeInode = try #require(beforeAttrs[.systemFileNumber] as? NSNumber)

        let plan = try MCPRequestQueue.previewResolvedPrune(
            before: Date(timeIntervalSince1970: 1_000_000),
            from: queueURL,
            protectedRequestIDs: { [] }
        )
        _ = try MCPRequestQueue.pruneResolved(plan, protectedRequestIDs: { [] })

        let afterAttrs = try FileManager.default.attributesOfItem(atPath: queueURL.path)
        let afterInode = try #require(afterAttrs[.systemFileNumber] as? NSNumber)
        #expect(afterInode == beforeInode)
    }
}
