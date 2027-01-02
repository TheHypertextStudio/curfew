import Darwin
import Foundation

/// Process discovery and escalating termination helpers for resident
/// `CurfewWidget` extensions across atomic in-place app updates.
enum WidgetExtensionProcessControl {
    private static let executableSuffix =
        "/Contents/PlugIns/CurfewWidget.appex/Contents/MacOS/CurfewWidget"
    private static let widgetExecutableName = "CurfewWidget"
    private static let terminationPollAttempts = 15
    private static let terminationPollIntervalMicros: useconds_t = 10000

    static func terminateResident(
        extensionBundleIdentifier: String,
        expectedAppURL: URL
    ) -> Int {
        let matchingPIDs = residentPIDs(
            extensionBundleIdentifier: extensionBundleIdentifier,
            expectedAppURL: expectedAppURL
        )
        return terminatePIDs(matchingPIDs)
    }

    static func residentPIDs(
        extensionBundleIdentifier: String,
        expectedAppURL: URL
    ) -> [pid_t] {
        let bufferCount = proc_listallpids(nil, 0)
        guard bufferCount > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(bufferCount) + 64)
        let pidCount = pids.withUnsafeMutableBytes { raw in
            proc_listallpids(raw.baseAddress, Int32(raw.count))
        }
        guard pidCount > 0 else { return [] }
        let selfPID = getpid()
        var matches: [pid_t] = []

        for index in 0 ..< min(Int(pidCount), pids.count) {
            let pid = pids[index]
            guard pid > 0, pid != selfPID else { continue }
            let name = processName(for: pid)
            let path = executablePath(for: pid)
            let isCandidate = name == widgetExecutableName
                || (path?.hasSuffix(executableSuffix) == true)
            guard isCandidate else { continue }
            let args = processArguments(for: pid)
            if matchesProcess(
                executablePath: path,
                arguments: args,
                extensionBundleIdentifier: extensionBundleIdentifier,
                expectedAppURL: expectedAppURL
            ) {
                matches.append(pid)
            }
        }
        return matches
    }

    /// Matches a candidate process against `extensionBundleIdentifier` using
    /// ExtensionKit's `-LaunchArguments` `serviceName` first (which remains
    /// intact in process memory after atomic app replacement unlinks the old
    /// binary), falling back to the executable path and appex bundle ID.
    static func matchesProcess(
        executablePath: String?,
        arguments: [String],
        extensionBundleIdentifier: String,
        expectedAppURL: URL,
        bundleIdentifierForAppexPath: (String) -> String? = {
            Bundle(url: URL(fileURLWithPath: $0))?.bundleIdentifier
        }
    ) -> Bool {
        if let serviceName = launchArgumentsServiceName(from: arguments) {
            return serviceName == extensionBundleIdentifier
        }
        guard let candidatePath = executablePath ?? arguments.first,
              candidatePath.hasSuffix(executableSuffix)
        else {
            return false
        }
        let appexPath = String(candidatePath.dropLast("/Contents/MacOS/CurfewWidget".count))
        let expectedBundlePath = expectedAppURL.standardizedFileURL.path
        return bundleIdentifierForAppexPath(appexPath) == extensionBundleIdentifier
            || appexPath.hasPrefix(expectedBundlePath + "/")
    }

    /// Extracts ExtensionKit's `serviceName` from `-LaunchArguments <base64 JSON>`.
    static func launchArgumentsServiceName(from arguments: [String]) -> String? {
        guard let flagIndex = arguments.firstIndex(of: "-LaunchArguments"),
              flagIndex + 1 < arguments.count,
              let data = Data(base64Encoded: arguments[flagIndex + 1]),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }
        return object["serviceName"] as? String
    }

    /// Sends `SIGTERM`, polls briefly for clean exit, and escalates any
    /// surviving process (such as a Mach-suspended RunningBoard extension) to
    /// `SIGKILL` before waiting briefly again.
    static func terminatePIDs(
        _ pids: [pid_t],
        sendSignal: (pid_t, Int32) -> Int32 = { kill($0, $1) },
        isProcessAlive: (pid_t) -> Bool = defaultIsProcessAlive,
        sleepMicroseconds: (useconds_t) -> Void = { usleep($0) }
    ) -> Int {
        guard !pids.isEmpty else { return 0 }
        var signaled = pids.filter { sendSignal($0, SIGTERM) == 0 }
        guard !signaled.isEmpty else { return 0 }

        var remaining = waitForExit(
            signaled,
            isProcessAlive: isProcessAlive,
            sleepMicroseconds: sleepMicroseconds
        )
        if !remaining.isEmpty {
            let killed = remaining.filter { sendSignal($0, SIGKILL) == 0 }
            remaining = waitForExit(
                killed,
                isProcessAlive: isProcessAlive,
                sleepMicroseconds: sleepMicroseconds
            )
            signaled = Array(Set(signaled).subtracting(remaining))
        }
        return signaled.count
    }

    static func defaultIsProcessAlive(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    private static func waitForExit(
        _ pids: [pid_t],
        isProcessAlive: (pid_t) -> Bool,
        sleepMicroseconds: (useconds_t) -> Void
    ) -> [pid_t] {
        var remaining = pids.filter(isProcessAlive)
        var attempts = 0
        while !remaining.isEmpty, attempts < terminationPollAttempts {
            sleepMicroseconds(terminationPollIntervalMicros)
            remaining = remaining.filter(isProcessAlive)
            attempts += 1
        }
        return remaining
    }

    private static func processName(for pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 256)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(
            bytes: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) },
            encoding: .utf8
        )
    }

    private static func executablePath(for pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(
            bytes: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) },
            encoding: .utf8
        )
    }

    /// Reads `argv` from kernel process memory via `KERN_PROCARGS2`, which
    /// remains readable even after an atomic update unlinks the old binary.
    static func processArguments(for pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0,
              size > MemoryLayout<Int32>.size
        else {
            return []
        }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else {
            return []
        }
        let argc = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        guard argc > 0 else { return [] }
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 {
            index += 1
        }
        while index < size, buffer[index] == 0 {
            index += 1
        }
        var arguments: [String] = []
        while index < size, arguments.count < Int(argc) {
            let start = index
            while index < size, buffer[index] != 0 {
                index += 1
            }
            if let argument = String(bytes: buffer[start ..< index], encoding: .utf8) {
                arguments.append(argument)
            }
            index += 1
        }
        return arguments
    }
}
