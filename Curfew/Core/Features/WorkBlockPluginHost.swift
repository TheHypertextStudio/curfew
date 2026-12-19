import CurfewKit
import Foundation
import OSLog

private let pluginLogger = Logger(
    subsystem: "studio.hypertext.curfew",
    category: "work-block-plugins"
)

/// Something that can start, extend, describe and end work blocks. The
/// calendar, scripts, agents and local apps are providers, and the engine
/// treats them all alike.
@MainActor
protocol WorkBlockProvider: AnyObject {
    var providerID: String { get }
    var displayName: String { get }
    func startProviding()
    func stopProviding()
}

/// Runs the owner's script and agent plugins and turns each line they print
/// into a provider event.
///
/// Each plugin lives in its own folder under `Plugins/<id>/` with a
/// `plugin.json`. Curfew runs its command from that folder and restarts it
/// when it exits, waiting longer after each quick exit so a broken plugin
/// cannot spin.
@MainActor
final class WorkBlockPluginHost: WorkBlockProvider {
    struct Launcher {
        /// Starts the command and returns a handle that stops it.
        var run: @MainActor (
            _ manifest: WorkBlockPluginManifest,
            _ folder: URL,
            _ onOutput: @escaping @Sendable (Data) -> Void,
            _ onExit: @escaping @Sendable () -> Void
        ) throws -> () -> Void
    }

    nonisolated static var defaultDirectory: URL {
        SharedPaths.applicationSupport.appendingPathComponent("Plugins", isDirectory: true)
    }

    let providerID = "plugins"
    let displayName = "Scripts and agents"
    private let directory: URL
    private let launcher: Launcher
    private let apply: @MainActor (WorkBlockProviderEvent) -> Bool
    private var running: [String: () -> Void] = [:]
    private var restartDelay: [String: TimeInterval] = [:]
    private var isStarted = false
    private(set) var manifests: [WorkBlockPluginManifest] = []

    init(
        directory: URL = WorkBlockPluginHost.defaultDirectory,
        launcher: Launcher = .process,
        apply: @escaping @MainActor (WorkBlockProviderEvent) -> Bool
    ) {
        self.directory = directory
        self.launcher = launcher
        self.apply = apply
    }

    func startProviding() {
        start()
    }

    func stopProviding() {
        stop()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        manifests = WorkBlockPluginManifest.discover(in: directory)
        for manifest in manifests where manifest.runsCommand {
            launch(manifest)
        }
    }

    func stop() {
        isStarted = false
        running.values.forEach { $0() }
        running = [:]
    }

    private func launch(_ manifest: WorkBlockPluginManifest) {
        guard isStarted else { return }
        let reader = LineReaderBox(provider: manifest.id)
        let id = manifest.id
        let startedAt = Date()
        do {
            running[id] = try launcher.run(
                manifest,
                directory.appendingPathComponent(id, isDirectory: true),
                { data in
                    let events = reader.append(data)
                    guard !events.isEmpty else { return }
                    Task { @MainActor [weak self] in
                        for event in events { _ = self?.apply(event) }
                    }
                },
                {
                    Task { @MainActor [weak self] in self?.exited(id, startedAt: startedAt) }
                }
            )
        } catch {
            pluginLogger.error("A work block plugin could not start.")
            scheduleRestart(manifest)
        }
    }

    private func exited(_ id: String, startedAt: Date) {
        running[id] = nil
        guard let manifest = manifests.first(where: { $0.id == id }) else { return }
        // A plugin that ran a while earns a quick restart; one that keeps
        // dying waits up to five minutes between tries.
        if Date().timeIntervalSince(startedAt) > 60 { restartDelay[id] = nil }
        scheduleRestart(manifest)
    }

    private func scheduleRestart(_ manifest: WorkBlockPluginManifest) {
        let delay = restartDelay[manifest.id].map { min($0 * 2, 300) } ?? 5
        restartDelay[manifest.id] = delay
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated { self?.launch(manifest) }
        }
    }
}

/// The reader is fed from the pipe's own queue, so it keeps its state behind a lock.
private final class LineReaderBox: @unchecked Sendable {
    private var reader: WorkBlockProviderLineReader
    private let lock = NSLock()

    init(provider: String) {
        self.reader = WorkBlockProviderLineReader(provider: provider)
    }

    func append(_ data: Data) -> [WorkBlockProviderEvent] {
        lock.withLock { reader.append(data) }
    }
}

extension WorkBlockPluginHost.Launcher {
    nonisolated(unsafe) static let process = Self { manifest, folder, onOutput, onExit in
        guard let command = manifest.command else { throw CocoaError(.executableNotLoadable) }
        let process = Process()
        // A bare name such as `claude` is found on PATH, as a shell would.
        if command.hasPrefix("/") {
            process.executableURL = URL(fileURLWithPath: command)
            process.arguments = manifest.arguments
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [command] + manifest.arguments
        }
        process.currentDirectoryURL = folder
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                onOutput(data)
            }
        }
        process.terminationHandler = { _ in onExit() }
        try process.run()
        return {
            process.terminationHandler = nil
            if process.isRunning { process.terminate() }
        }
    }
}
