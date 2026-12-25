import AppKit
import Carbon
import Darwin
import Security

// Runs Curfew's real lock from a signed staging build against another app's
// full-screen Space, on a Mac with a real display. CI proves one such case on
// an unsigned build. See run.sh for how to start it.
//
// Ending the lock is the first concern. The lock is only windows of the build
// under test, so killing that process always gives the Mac back. Each lock
// therefore has its own killer, started before it and separate from this tool.

struct Case {
    let name: String
    /// How the other app takes the screen, or nil to lock over the desktop.
    let subject: SubjectMode?
    /// Whether the other app enters full screen after the lock has begun.
    var entersDuringLock = false
}

enum SubjectMode: String {
    case fullScreen = "full-screen"
    case presentation
    case secureInput = "secure-input"
}

let cases = [
    Case(name: "desktop", subject: nil),
    Case(name: "full-screen-app", subject: .fullScreen),
    Case(name: "full-screen-during-lock", subject: .fullScreen, entersDuringLock: true),
    Case(name: "presentation-app", subject: .presentation),
    Case(name: "secure-keyboard-entry", subject: .secureInput)
]
let secondsPerCase = 60
let lockDelay: TimeInterval = 30
let holdSeconds: TimeInterval = 8

// MARK: - The other app

@MainActor
final class Subject: NSObject, NSApplicationDelegate {
    let mode: SubjectMode
    let delay: TimeInterval
    var window: NSWindow?

    init(mode: SubjectMode, delay: TimeInterval) {
        self.mode = mode
        self.delay = delay
    }

    func applicationDidFinishLaunching(_: Notification) {
        let window = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 800, height: 500),
            styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false
        )
        window.title = "Lockout check"
        window.backgroundColor = .systemTeal
        window.collectionBehavior = .fullScreenPrimary
        window.makeKeyAndOrderFront(nil)
        self.window = window
        NSApp.activate()
        if mode == .secureInput { EnableSecureEventInput() }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            if mode == .presentation {
                NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching]
                window.styleMask = .borderless
                window.setFrame(NSScreen.main?.frame ?? .zero, display: true)
                window.level = .mainMenu + 1
            } else {
                window.toggleFullScreen(nil)
            }
        }
    }
}

// MARK: - What is on screen

struct ScreenWindow {
    let pid: pid_t
    let bounds: CGRect
    let layer: Int
    let alpha: Double
}

/// The front window that fills `display`, ignoring the window server's own.
func frontWindow(filling display: CGDirectDisplayID) -> ScreenWindow? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
        as? [[String: Any]] ?? []
    let frame = CGDisplayBounds(display)
    for entry in list {
        guard let box = entry[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: box) else { continue }
        let owner = entry[kCGWindowOwnerName as String] as? String ?? ""
        let window = ScreenWindow(
            pid: (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0,
            bounds: bounds,
            layer: (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
            alpha: (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
        )
        if window.layer >= 0, window.alpha >= 0.1, bounds.contains(frame),
           !["Window Server", "WindowServer"].contains(owner) {
            return window
        }
    }
    return nil
}

func activeDisplays() -> [CGDirectDisplayID] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    CGGetActiveDisplayList(16, &ids, &count)
    return Array(ids.prefix(Int(count)))
}

func lockCoversEveryDisplay(_ pid: pid_t) -> Bool {
    let displays = activeDisplays()
    return !displays.isEmpty && displays.allSatisfy { display in
        guard let front = frontWindow(filling: display) else { return false }
        return front.pid == pid && front.layer >= Int(CGWindowLevelForKey(.screenSaverWindow))
    }
}

func wait(_ seconds: TimeInterval, until condition: () -> Bool = { false }) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() { return true }
        usleep(200_000)
    }
    return condition()
}

// MARK: - Running one case

/// Every process this tool started, for the signal handler to end.
nonisolated(unsafe) var started: [pid_t] = []

func start(_ path: String, _ arguments: [String], environment: [String: String] = [:]) throws
    -> Process {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    started.append(process.processIdentifier)
    return process
}

func end(_ process: Process?) {
    guard let process else { return }
    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    process.waitUntilExit()
    started.removeAll { $0 == process.processIdentifier }
}

/// Kills the build under test after `seconds`, even if this tool has died.
/// It checks the path first, because macOS can hand a used number to another app.
func startKiller(for pid: pid_t, executable: String, after seconds: Int) throws {
    let killer = Process()
    killer.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
    killer.arguments = [
        "/bin/sh", "-c",
        "sleep \(seconds); case \"$(ps -o comm= -p \(pid))\" in \"$1\") kill -9 \(pid);; esac",
        "sh", executable
    ]
    killer.standardOutput = FileHandle.nullDevice
    killer.standardError = FileHandle.nullDevice
    try killer.run()
}

func report(at url: URL) -> [String: Any] {
    guard let data = try? Data(contentsOf: url),
          let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return [:] }
    return value
}

func run(_ item: Case, app: String, output: URL) throws -> [String: Any] {
    let tool = CommandLine.arguments[0]
    let state = output.appendingPathComponent("\(item.name)-state.json")
    var problems: [String] = []

    var subject: Process?
    defer { end(subject) }
    func startSubject(_ mode: SubjectMode) throws {
        subject = try start(tool, ["subject", mode.rawValue])
        let pid = subject?.processIdentifier
        let filled = wait(12) { frontWindow(filling: CGMainDisplayID())?.pid == pid }
        if !filled,
           !item.entersDuringLock { problems.append("The other app never filled the screen") }
    }

    // The lock starts five seconds after launch, so the other app goes first.
    if let mode = item.subject, !item.entersDuringLock { try startSubject(mode) }
    let build = try start(app, ["--supervisor-acceptance", "--background"], environment: [
        "CURFEW_ACCEPTANCE_REPORT": state.path
    ])
    defer { end(build) }
    try startKiller(for: build.processIdentifier, executable: app, after: secondsPerCase)
    let pid = build.processIdentifier
    let covered = wait(lockDelay) { lockCoversEveryDisplay(pid) }
    if !covered { problems.append("The lock did not cover every display") }
    if let mode = item.subject, item.entersDuringLock { try startSubject(mode) }

    // Going back to the other app must not uncover it for long.
    if let subject {
        NSRunningApplication(processIdentifier: subject.processIdentifier)?.activate()
    }
    if covered {
        if !wait(10, until: { lockCoversEveryDisplay(pid) }) {
            problems.append("The lock did not come back over the other app")
        }
        _ = wait(holdSeconds)
        if !lockCoversEveryDisplay(pid) { problems.append("The lock was lost") }
    }

    let shot = Process()
    shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    shot.arguments = ["-x", output.appendingPathComponent("\(item.name).png").path]
    try shot.run()
    shot.waitUntilExit()
    if !build.isRunning { problems.append("Curfew quit during the lock") }

    let recorded = report(at: state)
    end(build)
    if !wait(5, until: { !lockCoversEveryDisplay(pid) }) {
        problems.append("The lock was still there after Curfew was ended")
    }
    return ["name": item.name, "passed": problems.isEmpty, "problems": problems, "state": recorded]
}

// MARK: - The build under test

/// The executable in `bundle`, once it is known to be the isolated, signed
/// staging build. Any other build would lock the Mac with real settings.
func checkedExecutable(in bundle: Bundle) throws -> String {
    struct Refusal: Error, CustomStringConvertible { let description: String }
    guard bundle.bundleIdentifier == "studio.hypertext.apps.curfew.dev",
          bundle.object(forInfoDictionaryKey: "CurfewAcceptanceFixture") as? Bool == true,
          let executable = bundle.executablePath
    else { throw Refusal(description: "This build was not prepared for the lock check.") }
    var code: SecStaticCode?
    var team: SecRequirement?
    let rule = "anchor apple generic and certificate leaf[subject.OU] = \"T95VDD3A4W\""
    guard SecStaticCodeCreateWithPath(bundle.bundleURL as CFURL, [], &code) == errSecSuccess,
          SecRequirementCreateWithString(rule as CFString, [], &team) == errSecSuccess,
          let code,
          SecStaticCodeCheckValidity(
              code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), team
          ) == errSecSuccess
    else { throw Refusal(description: "The build is not signed by the Studio's team.") }
    let running = NSRunningApplication.runningApplications(
        withBundleIdentifier: "studio.hypertext.apps.curfew.dev"
    )
    guard running.isEmpty else { throw Refusal(description: "Curfew Dev is open. Quit it first.") }
    return executable
}

// MARK: - Entry point

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "subject",
   let mode = SubjectMode(rawValue: CommandLine.arguments[2]) {
    MainActor.assumeIsolated {
        let delegate = Subject(mode: mode, delay: 1)
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.delegate = delegate
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }
}

guard CommandLine.arguments.count == 3 else {
    print("usage: signed-lockout check <app> | <app> <output folder>")
    exit(2)
}

for signal in [SIGINT, SIGTERM, SIGHUP] {
    Darwin.signal(signal) { _ in
        started.forEach { kill($0, SIGKILL) }
        _exit(130)
    }
}

let app: String
let onlyChecks = CommandLine.arguments[1] == "check"
do {
    let path = CommandLine.arguments[onlyChecks ? 2 : 1]
    guard let bundle = Bundle(path: path) else {
        print("There is no build at \(path)")
        exit(2)
    }
    app = try checkedExecutable(in: bundle)
    if onlyChecks {
        print("Signed and prepared: \(path)")
        exit(0)
    }
} catch {
    print(error)
    exit(2)
}

let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
var results: [[String: Any]] = []
for item in cases {
    print("Locking: \(item.name)")
    do {
        try results.append(run(item, app: app, output: output))
    } catch {
        results.append(["name": item.name, "passed": false, "problems": ["\(error)"]])
    }
    let last = results[results.count - 1]
    print(last["passed"] as? Bool == true ? "  passed" : "  failed: \(last["problems"] ?? "")")
    _ = wait(3)
}

let summary: [String: Any] = ["displays": activeDisplays().count, "cases": results]
try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
    .write(to: output.appendingPathComponent("results.json"))
exit(results.allSatisfy { $0["passed"] as? Bool == true } ? 0 : 1)
