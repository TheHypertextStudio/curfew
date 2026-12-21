@testable import CurfewKit
import Foundation
import XCTest

final class OpenAICompatibleWorkBlockJudgeTests: XCTestCase {
    private let sampleInput = WorkBlockJudgeInput(
        blockKey: "block-1",
        contexts: [
            WorkBlockContext(
                title: "Ship Curfew release",
                details: "Fix signing and run verification tests."
            )
        ],
        allowList: WorkBlockAllowList(applicationBundleIDs: ["com.apple.dt.Xcode"])
    )

    private let sampleChange = EnvironmentChange(
        kind: .tab,
        bundleID: "com.google.Chrome",
        appName: "Google Chrome",
        url: "https://developer.apple.com/documentation",
        tabTitle: "Apple Developer Documentation"
    )

    func testRejectsInsecureNonLoopbackEndpoint() throws {
        XCTAssertNil(
            try OpenAICompatibleWorkBlockJudge(
                endpointURL: XCTUnwrap(URL(string: "http://example.com:8099")),
                model: "test-model"
            )
        )
        XCTAssertNotNil(
            try OpenAICompatibleWorkBlockJudge(
                endpointURL: XCTUnwrap(URL(string: "http://127.0.0.1:8099")),
                model: "test-model"
            )
        )
        XCTAssertNotNil(
            try OpenAICompatibleWorkBlockJudge(
                endpointURL: XCTUnwrap(URL(string: "http://localhost:8099")),
                model: "test-model"
            )
        )
        XCTAssertNotNil(
            try OpenAICompatibleWorkBlockJudge(
                endpointURL: XCTUnwrap(URL(string: "https://studio.tailnet.ts.net:8099")),
                model: "test-model"
            )
        )
    }

    func testParsesAllowVerdictAndNormalizesURL() async throws {
        let payload: [String: Any] = [
            "decision": "allow",
            "reason": "Apple docs help ship Curfew",
            "scope": "host"
        ]
        let content = try XCTUnwrap(
            String(
                bytes: JSONSerialization.data(withJSONObject: payload),
                encoding: .utf8
            )
        )
        let data = try JSONSerialization.data(
            withJSONObject: ["choices": [["message": ["content": content]]]]
        )
        let judge = try XCTUnwrap(
            try OpenAICompatibleWorkBlockJudge(
                endpointURL: XCTUnwrap(URL(string: "http://127.0.0.1:8099")),
                model: "local-test",
                apiKey: "secret-key"
            ) { request in
                XCTAssertEqual(request.url?.path, "/v1/chat/completions")
                XCTAssertEqual(
                    request.value(forHTTPHeaderField: "Authorization"),
                    "Bearer secret-key"
                )
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (data, response)
            }
        )

        let answer = try await judge.judge(sampleChange, input: sampleInput)
        XCTAssertEqual(answer.decision, .allow)
        XCTAssertEqual(answer.cacheScope, .host)
        XCTAssertEqual(answer.reason, "Apple docs help ship Curfew")
    }

    func testStripsThinkingAndMarkdownFenceOnBlockVerdict() async throws {
        let raw = """
        <think>News is off-task for shipping Curfew.</think>
        ```json
        {"decision":"block","reason":"News distracts from shipping Curfew","scope":"host"}
        ```
        """
        let envelope = ["choices": [["message": ["content": raw]]]]
        let data = try JSONSerialization.data(withJSONObject: envelope)
        let judge = try XCTUnwrap(
            try OpenAICompatibleWorkBlockJudge(
                endpointURL: XCTUnwrap(URL(string: "http://localhost:8099/v1")),
                model: "local-test"
            ) { request in
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (data, response)
            }
        )

        let answer = try await judge.judge(sampleChange, input: sampleInput)
        XCTAssertEqual(answer.decision, .block)
        XCTAssertEqual(answer.cacheScope, .host)
        XCTAssertEqual(answer.reason, "News distracts from shipping Curfew")
    }

    func testThrowsUnavailableOnMalformedJSONAndNon200() async throws {
        let badJSON = try XCTUnwrap(
            try OpenAICompatibleWorkBlockJudge(
                endpointURL: XCTUnwrap(URL(string: "http://127.0.0.1:8099")),
                model: "local-test"
            ) { request in
                let body = #"{"choices":[{"message":{"content":"not json"}}]}"#
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (Data(body.utf8), response)
            }
        )
        do {
            _ = try await badJSON.judge(sampleChange, input: sampleInput)
            XCTFail("Expected unavailable error for malformed JSON")
        } catch let error as WorkBlockModelJudgeError {
            XCTAssertEqual(error, .unavailable)
        }

        let serverError = try XCTUnwrap(
            try OpenAICompatibleWorkBlockJudge(
                endpointURL: XCTUnwrap(URL(string: "http://127.0.0.1:8099")),
                model: "local-test"
            ) { request in
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 500,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (Data(), response)
            }
        )
        let actorJudge = WorkBlockJudge(
            safety: WorkBlockSafetySet(ownBundleID: "studio.hypertext.apps.curfew"),
            model: serverError
        )
        let verdict = await actorJudge.verdict(for: sampleChange, input: sampleInput)
        XCTAssertEqual(verdict.decision, .block)
        XCTAssertEqual(verdict.decidedBy, .failClosed)
    }
}
