@testable import Curfew
import CurfewKit
import Foundation
import Testing

@MainActor
struct WorkBlockEndpointServerTests {
    @Test func theLoopbackEndpointStartsABlockOnlyWithTheToken() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("endpoint-\(UUID().uuidString)", isDirectory: true)
        let coordinator = WorkBlockCoordinator(store: WorkBlockStore(directory: directory))
        coordinator.saveProfile(WorkBlockProfile(name: "Snorkel"))
        let portFile = directory.appendingPathComponent("endpoint.json")
        let token = String(repeating: "b", count: 64)
        let server = WorkBlockEndpointServer(
            coordinator: coordinator,
            token: { token },
            portFile: portFile
        )
        server.start()
        defer { server.stop() }

        var url: URL?
        for _ in 0 ..< 50 where url == nil {
            try await Task.sleep(for: .milliseconds(100))
            if let data = try? Data(contentsOf: portFile),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                url = object["url"].flatMap(URL.init(string:))
            }
        }
        let endpoint = try #require(url)
        #expect(endpoint.host == "127.0.0.1")
        let until = ISO8601DateFormatter().string(from: Date().addingTimeInterval(1800))
        let body = Data(
            #"{"schemaVersion":"work-block-start/1","profile":"Snorkel","until":"\#(until)"}"#
                .utf8
        )

        func post(_ authorization: String?) async throws -> (Int, Data) {
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let authorization { request.setValue(
                authorization,
                forHTTPHeaderField: "Authorization"
            ) }
            let (data, response) = try await URLSession.shared.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        }

        #expect(try await post(nil).0 == 401)
        #expect(try await post("Bearer nope").0 == 401)
        #expect(coordinator.currentPolicy(at: Date()) == nil)
        let (status, data) = try await post("Bearer \(token)")
        #expect(status == 200)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: String]
        #expect(object?["status"] == "started")
        #expect(coordinator.currentPolicy(at: Date())?.blocks.first?.source == .hook)
    }
}
