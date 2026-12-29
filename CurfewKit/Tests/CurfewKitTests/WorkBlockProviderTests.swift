@testable import CurfewKit
import Foundation
import Testing

@Suite("Work block providers")
struct WorkBlockProviderTests {
    private let observed = "2027-01-15T08:00:00Z"
    private var observedDate: Date {
        WorkBlockStartRequest.parseInstant(observed)!
    }

    private func line(_ json: String) -> Data {
        Data((json + "\n").utf8)
    }

    private var started: String {
        #"{"schemaVersion":"work-block-provider/1","type":"started","provider":"plan-my-day","#
            + #""observedAt":"2027-01-15T08:00:00Z","key":"deep-1","start":"2027-01-15T08:00:00Z","#
            + #""plannedEnd":"2027-01-15T09:00:00Z","context":{"title":"Write the Snorkel report","#
            + #""details":"Section 2","requiredApps":[{"platform":"macos","id":"com.apple.dt.Xcode"},"#
            + #"{"platform":"android","id":"com.slack"}],"requiredSites":[{"host":"docs.google.com"}]}}"#
    }

    @Test("A started event decodes with its context")
    func decodeStarted() throws {
        let event = try WorkBlockProviderEvent.decodeWire(Data(started.utf8))
        #expect(event.kind == .started)
        #expect(event.engineKey == "plan-my-day/deep-1")
        #expect(event.context?.requiredApps == ["com.apple.dt.Xcode"])
        #expect(event.context?.requiredSites.map(\.origin) == ["https://docs.google.com"])
    }

    @Test("Events that break the schema are refused", arguments: [
        // swiftlint:disable:next line_length
        #"{"schemaVersion":"work-block-provider/2","type":"health","provider":"a","observedAt":"2027-01-15T08:00:00Z","healthy":true}"#,
        // swiftlint:disable:next line_length
        #"{"schemaVersion":"work-block-provider/1","type":"health","provider":"A B","observedAt":"2027-01-15T08:00:00Z","healthy":true}"#,
        // swiftlint:disable:next line_length
        #"{"schemaVersion":"work-block-provider/1","type":"health","provider":"a","observedAt":"2027-01-15T08:00:00Z"}"#,
        // swiftlint:disable:next line_length
        #"{"schemaVersion":"work-block-provider/1","type":"started","provider":"a","observedAt":"2027-01-15T08:00:00Z","key":"k"}"#,
        // swiftlint:disable:next line_length
        #"{"schemaVersion":"work-block-provider/1","type":"ended","provider":"a","observedAt":"2027-01-15T08:00:00Z","key":"k","extra":1}"#,
        #"{"schemaVersion":"work-block-provider/1","type":"ended","provider":"a","observedAt":"yesterday","key":"k"}"#
    ])
    func refused(json: String) {
        #expect(throws: WorkBlockProviderError.malformedEvent) {
            try WorkBlockProviderEvent.decodeWire(Data(json.utf8))
        }
    }

    @Test("The line reader splits output, skips bad lines and ignores other providers")
    func lineReader() {
        var reader = WorkBlockProviderLineReader(provider: "plan-my-day")
        let other = started.replacingOccurrences(of: "plan-my-day", with: "docket")
        var events = reader.append(Data(started.prefix(40).utf8))
        #expect(events.isEmpty)
        events = reader.append(line(String(started.dropFirst(40))) + line("not json") + line(other))
        events += reader.append(Data("\n\n".utf8))
        events += reader.append(line(started))
        #expect(events.count == 2)
        #expect(reader.rejectedLines == 2)
    }

    @Test("A plugin event starts, extends, updates and cannot shorten a block")
    func engineApply() throws {
        var engine = WorkBlockEngine()
        let start = try WorkBlockProviderEvent.decodeWire(Data(started.utf8))
        let didStart = engine.apply(start)
        #expect(didStart)
        let hourLater = observedDate.addingTimeInterval(3600)
        engine.apply(WorkBlockProviderEvent(
            kind: .extended, provider: "plan-my-day",
            observedAt: observedDate.addingTimeInterval(1),
            key: "deep-1", plannedEnd: hourLater.addingTimeInterval(1800)
        ))
        engine.apply(WorkBlockProviderEvent(
            kind: .extended, provider: "plan-my-day",
            observedAt: observedDate.addingTimeInterval(2),
            key: "deep-1", plannedEnd: observedDate.addingTimeInterval(60)
        ))
        engine.apply(WorkBlockProviderEvent(
            kind: .contextUpdated, provider: "plan-my-day",
            observedAt: observedDate.addingTimeInterval(3), key: "deep-1",
            context: WorkBlockContext(title: "Write the Snorkel report", details: "Section 3")
        ))
        let ended = engine.apply(WorkBlockProviderEvent(
            kind: .ended, provider: "plan-my-day", observedAt: observedDate.addingTimeInterval(4),
            key: "deep-1"
        ))
        #expect(ended == false)
        let block = try #require(engine.policy(at: observedDate.addingTimeInterval(5))?.blocks
            .first)
        #expect(block.plannedEnd == hourLater.addingTimeInterval(1800))
        #expect(block.context.details == "Section 3")
        #expect(block.source == .hook)
    }

    @Test("A provider ends an open-ended block, and health marks it")
    func openEnded() {
        var engine = WorkBlockEngine()
        engine.apply(WorkBlockProviderEvent(
            kind: .started, provider: "timer", observedAt: observedDate, key: "t",
            start: observedDate, context: WorkBlockContext(title: "Focus")
        ))
        engine.apply(WorkBlockProviderEvent(
            kind: .health, provider: "timer", observedAt: observedDate.addingTimeInterval(1),
            healthy: false
        ))
        #expect(engine.policy(at: observedDate.addingTimeInterval(1))?.state == .unhealthy)
        let ended = engine.apply(WorkBlockProviderEvent(
            kind: .ended, provider: "timer", observedAt: observedDate.addingTimeInterval(2),
            key: "t"
        ))
        #expect(ended)
        #expect(engine.policy(at: observedDate.addingTimeInterval(3)) == nil)
    }

    @Test("Manifests decode, and command plugins need a command")
    func manifests() throws {
        let script = try WorkBlockPluginManifest.decode(Data(
            // swiftlint:disable:next line_length
            #"{"schemaVersion":"work-block-plugin/1","id":"plan-my-day","name":"Plan my day","kind":"agent","command":"/usr/local/bin/claude","arguments":["-p","plan"]}"#
                .utf8
        ))
        #expect(script.runsCommand)
        #expect(script.arguments == ["-p", "plan"])
        #expect(throws: WorkBlockProviderError.malformedManifest) {
            try WorkBlockPluginManifest.decode(Data(
                #"{"schemaVersion":"work-block-plugin/1","id":"x","name":"X","kind":"script"}"#.utf8
            ))
        }
        let callback = try WorkBlockPluginManifest.decode(Data(
            #"{"schemaVersion":"work-block-plugin/1","id":"x","name":"X","kind":"callback"}"#.utf8
        ))
        #expect(callback.runsCommand == false)
    }

    @Test("Discovery reads one folder per plugin and skips mismatched folders")
    func discovery() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("plugins-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for (folder, id) in [("timer", "timer"), ("wrong", "other"), ("broken", "broken")] {
            let dir = root.appendingPathComponent(folder, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let body = folder == "broken" ? "{" :
                #"{"schemaVersion":"work-block-plugin/1","id":"\#(id)","name":"T","kind":"callback"}"#
            try Data(body.utf8).write(to: dir.appendingPathComponent("plugin.json"))
        }
        #expect(WorkBlockPluginManifest.discover(in: root).map(\.id) == ["timer"])
    }

    @Test("The endpoint takes provider events with the token")
    func endpoint() async {
        let token = String(repeating: "b", count: 64)
        let recorder = ProviderEventRecorder()
        let handler = WorkBlockEndpointHandler(
            token: token,
            apply: { _ in .failure(.malformedRequest) },
            applyProviderEvent: { event in
                await recorder.append(event)
                return true
            }
        )
        let body = Data(started.utf8)
        func request(_ auth: String) -> Data {
            Data((
                "POST /v2/provider-events HTTP/1.1\r\nHost: 127.0.0.1\r\n"
                    + "Authorization: \(auth)\r\nContent-Length: \(body.count)\r\n\r\n"
            ).utf8) + body
        }
        #expect(await handler.respond(to: request("Bearer \(token)"), from: "127.0.0.1")
            .status == 200)
        #expect(await handler.respond(to: request("Bearer nope"), from: "127.0.0.1")
            .status == 401)
        #expect(await handler.respond(to: request("Bearer \(token)"), from: "10.0.0.2")
            .status == 403)
        #expect(await recorder.count == 1)
    }

    @Test("Explicit source keeps Docket blocks and health separate from hooks")
    func sourceIsolation() throws {
        var engine = WorkBlockEngine()
        let start = WorkBlockProviderEvent(
            kind: .started, provider: "docket", observedAt: observedDate,
            key: "session-1", start: observedDate,
            context: WorkBlockContext(title: "Ship Curfew", details: "Finish sync")
        )
        let started = engine.apply(start, source: .docket)
        #expect(started)
        let block = try #require(engine.blocks.first)
        #expect(block.source == .docket)
        #expect(block.key == "session-1")

        let docketUnhealthy = engine.apply(
            WorkBlockProviderEvent(
                kind: .health, provider: "docket", observedAt: observedDate, healthy: false
            ),
            source: .docket
        )
        #expect(docketUnhealthy)
        #expect(engine.policy(at: observedDate)?.state == .unhealthy)
        let hookHealthy = engine.apply(
            WorkBlockProviderEvent(
                kind: .health, provider: "my-script", observedAt: observedDate, healthy: true
            )
        )
        #expect(hookHealthy)
        #expect(engine.policy(at: observedDate)?.state == .unhealthy)
        let ended = engine.apply(
            WorkBlockProviderEvent(
                kind: .ended, provider: "docket", observedAt: observedDate.addingTimeInterval(2),
                key: "session-1"
            ),
            source: .docket
        )
        #expect(ended)
        #expect(engine.policy(at: observedDate.addingTimeInterval(3)) == nil)
    }
}

private actor ProviderEventRecorder {
    private(set) var events: [WorkBlockProviderEvent] = []
    var count: Int { events.count }

    func append(_ event: WorkBlockProviderEvent) {
        events.append(event)
    }
}
