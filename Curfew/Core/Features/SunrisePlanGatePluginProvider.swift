import CurfewKit
import Foundation
import OSLog

private let gatePluginLogger = Logger(
    subsystem: "studio.hypertext.curfew",
    category: "sunrise-plan-gate"
)

/// Runs user-installed `sunrise-gate-plugin/1` plugins under Curfew's `Plugins/`
/// directory so any script, CLI, or app can supply daily-plan gate state.
struct SunrisePlanGatePluginProvider: SunrisePlanGateProviding {
    struct Runner: Sendable {
        var run: @Sendable (
            _ manifest: SunrisePlanGateManifest,
            _ folder: URL,
            _ action: String,
            _ stdin: Data?
        ) async throws -> Data
    }

    let providerID = "plugins"
    let displayName = "Daily plan plugins"

    let directory: URL
    private let runner: Runner

    init(
        directory: URL = WorkBlockPluginHost.defaultDirectory,
        runner: Runner = .process
    ) {
        self.directory = directory
        self.runner = runner
    }

    func checkGate(at date: Date) async -> SunrisePlanGateStatus {
        let manifests = SunrisePlanGateManifest.discover(in: directory)
        guard !manifests.isEmpty else { return .unconfigured }

        var openSnapshots: [SunrisePlanGateSnapshot] = []
        for manifest in manifests {
            let folder = directory.appendingPathComponent(manifest.id, isDirectory: true)
            do {
                let data = try await runner.run(manifest, folder, "check", nil)
                let snapshot = try SunrisePlanGateSnapshot.decodeWire(data, observedAt: date)
                if !snapshot.isOpen {
                    return .resolved(snapshot)
                }
                openSnapshots.append(snapshot)
            } catch let error as GatePluginProcessError {
                gatePluginLogger.error(
                    "Sunrise gate plugin \(manifest.id, privacy: .public) failed to report status."
                )
                if case .nonZeroExit(_, let detail) = error, let detail, !detail.isEmpty {
                    return .unavailable("\(manifest.name): \(detail)")
                }
                return .unavailable("\(manifest.name) didn't return a valid plan status.")
            } catch {
                gatePluginLogger.error(
                    "Sunrise gate plugin \(manifest.id, privacy: .public) failed to report status."
                )
                return .unavailable("\(manifest.name) didn't return a valid plan status.")
            }
        }

        guard let first = openSnapshots.first else { return .unconfigured }
        let mergedItems = Array(
            openSnapshots.flatMap(\.items).prefix(SunrisePlanGateSnapshot.maximumItems)
        )
        return .resolved(SunrisePlanGateSnapshot(
            gateID: first.gateID,
            providerName: first.providerName,
            state: .open,
            summary: first.summary,
            items: mergedItems,
            actionTitle: first.actionTitle,
            actionURL: first.actionURL,
            observedAt: date
        ))
    }

    func acknowledgeCompletion(_ completion: SunrisePlanGateCompletion, at _: Date) async {
        let manifests = SunrisePlanGateManifest.discover(in: directory)
            .filter(\.supportsAcknowledge)
        guard !manifests.isEmpty else { return }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let payload = try? encoder.encode(completion) else { return }

        for manifest in manifests {
            let folder = directory.appendingPathComponent(manifest.id, isDirectory: true)
            do {
                _ = try await runner.run(manifest, folder, "acknowledge", payload)
            } catch {
                gatePluginLogger.notice(
                    "Sunrise gate plugin \(manifest.id, privacy: .public) acknowledgment skipped."
                )
            }
        }
    }
}

private enum GatePluginProcessError: Error {
    case timedOut
    case nonZeroExit(Int32, String?)
    case outputTooLarge
}

extension SunrisePlanGatePluginProvider.Runner {
    static let maximumOutputBytes = 64 * 1024
    static let maximumStderrBytes = 4 * 1024
    static let timeoutDuration: Duration = .seconds(10)

    static let process = Self { manifest, folder, action, stdinData in
        let process = Process()
        let environment = PluginProcessEnvironment.augmentedEnvironment(
            extra: ["CURFEW_SUNRISE_ACTION": action]
        )
        PluginProcessEnvironment.configure(
            process,
            command: manifest.command,
            arguments: manifest.arguments,
            folder: folder,
            environment: environment
        )

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        let stdinPipe: Pipe? = stdinData == nil ? nil : Pipe()
        process.standardInput = stdinPipe

        let outputTask = Task.detached(priority: .utility) { () throws -> Data in
            let stderrBox = StderrCaptureBox(limit: maximumStderrBytes)
            stderr.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    stderrBox.append(chunk)
                }
            }
            defer { stderr.fileHandleForReading.readabilityHandler = nil }

            try process.run()
            if let stdinPipe, let stdinData {
                try? stdinPipe.fileHandleForWriting.write(contentsOf: stdinData)
                try? stdinPipe.fileHandleForWriting.close()
            }
            let handle = stdout.fileHandleForReading
            var buffer = Data()
            while let chunk = try handle.read(upToCount: 4096), !chunk.isEmpty {
                buffer.append(chunk)
                if buffer.count > maximumOutputBytes {
                    process.terminate()
                    throw GatePluginProcessError.outputTooLarge
                }
            }
            process.waitUntilExit()
            let remainingStderr = stderr.fileHandleForReading.readDataToEndOfFile()
            if !remainingStderr.isEmpty {
                stderrBox.append(remainingStderr)
            }
            guard process.terminationStatus == 0 else {
                let detail = Self.firstErrorLine(from: stderrBox.snapshot())
                throw GatePluginProcessError.nonZeroExit(process.terminationStatus, detail)
            }
            return buffer
        }

        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Data.self) { group in
                group.addTask { try await outputTask.value }
                group.addTask {
                    try await Task.sleep(for: timeoutDuration)
                    process.terminate()
                    outputTask.cancel()
                    throw GatePluginProcessError.timedOut
                }
                guard let result = try await group.next() else {
                    throw GatePluginProcessError.timedOut
                }
                group.cancelAll()
                return result
            }
        } onCancel: {
            process.terminate()
            outputTask.cancel()
        }
    }

    private static func firstErrorLine(from data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(whereSeparator: \.isNewline) {
            let sanitized = line.unicodeScalars
                .filter { !CharacterSet.controlCharacters.contains($0) }
                .map(String.init)
                .joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !sanitized.isEmpty {
                return String(sanitized.prefix(160))
            }
        }
        return nil
    }
}

private final class StderrCaptureBox: @unchecked Sendable {
    private let limit: Int
    private let lock = NSLock()
    private var buffer = Data()

    init(limit: Int) {
        self.limit = limit
    }

    func append(_ data: Data) {
        lock.withLock {
            guard buffer.count < limit else { return }
            let remaining = limit - buffer.count
            buffer.append(data.prefix(remaining))
        }
    }

    func snapshot() -> Data {
        lock.withLock { buffer }
    }
}
