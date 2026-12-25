import AppKit

/// Writes what a gate's windows receive to the log, so a morning screen that
/// stops responding shows whether Curfew lost the keyboard, never got the
/// input, or got it and did nothing.
///
/// A line is written only when something changed, and never more often than
/// ``minimumInterval``; whatever happens in between is added to the next one.
/// It counts keys and clicks. It never holds a character, a key code, an
/// answer or a window's title.
@MainActor
final class CoveringInputLog {
    static let minimumInterval: TimeInterval = 3
    /// How often the window list is read while nothing about focus changes.
    static let windowListInterval: TimeInterval = 10

    enum Responder: String {
        case textField = "text field"
        case other
        case none
    }

    /// Another app's window near or over the gate.
    struct OtherWindow: Equatable {
        let owner: String
        let layer: Int
        let bounds: CGRect
    }

    struct State: Equatable {
        var isActive = false
        var keyDisplay: CGDirectDisplayID?
        var responder: Responder = .none
        var frontmostApp: String?
    }

    private struct Counts: Equatable {
        var keys = 0
        var controlClicks = 0
        var backgroundClicks = 0
        var keyLosses = 0
        var longestLoss: TimeInterval = 0
    }

    private let now: () -> TimeInterval
    private let state: () -> State
    private let otherWindows: () -> [OtherWindow]
    private let write: (String) -> Void
    private var counts = Counts()
    private var lastState: State?
    private var windows: [OtherWindow] = []
    private var lastWindows: [OtherWindow] = []
    private var windowsReadAt: TimeInterval?
    private var writtenAt: TimeInterval?
    private var keyLostAt: TimeInterval?

    init(
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        state: @escaping () -> State,
        otherWindows: @escaping () -> [OtherWindow],
        write: @escaping (String) -> Void
    ) {
        self.now = now
        self.state = state
        self.otherWindows = otherWindows
        self.write = write
    }

    func keyPressed() {
        counts.keys += 1
    }

    func clicked(onControl: Bool) {
        if onControl {
            counts.controlClicks += 1
        } else {
            counts.backgroundClicks += 1
        }
    }

    func resignedKey() {
        counts.keyLosses += 1
        keyLostAt = keyLostAt ?? now()
        windowsReadAt = nil
        update()
    }

    func becameKey() {
        endLoss()
        windowsReadAt = nil
        update()
    }

    /// Called on every stage check while a gate shows.
    func update() {
        let time = now()
        if let writtenAt, time - writtenAt < Self.minimumInterval {
            return
        }
        let current = state()
        if current != lastState || windowsReadAt
            .map({ time - $0 >= Self.windowListInterval }) ?? true {
            windows = otherWindows()
            windowsReadAt = time
        }
        guard current != lastState || windows != lastWindows || counts != Counts() else { return }
        write(line(current, at: time))
        writtenAt = time
        lastState = current
        lastWindows = windows
        counts = Counts()
    }

    /// The gate is gone; the next one starts a fresh record.
    func reset() {
        counts = Counts()
        lastState = nil
        windows = []
        lastWindows = []
        windowsReadAt = nil
        writtenAt = nil
        keyLostAt = nil
    }

    private func endLoss() {
        guard let keyLostAt else { return }
        counts.longestLoss = max(counts.longestLoss, now() - keyLostAt)
        self.keyLostAt = nil
    }

    private func line(_ state: State, at time: TimeInterval) -> String {
        var parts = [
            "active \(state.isActive ? "yes" : "no")",
            "key display \(state.keyDisplay.map(String.init) ?? "none")",
            "focus \(state.responder.rawValue)",
            "front \(state.frontmostApp ?? "unknown")",
            "keys \(counts.keys)",
            "clicks \(counts.controlClicks) on controls, \(counts.backgroundClicks) on background"
        ]
        if counts.keyLosses > 0 || counts.longestLoss > 0 {
            parts.append(
                "keyboard lost \(counts.keyLosses)x, longest \(Self.seconds(counts.longestLoss))"
            )
        }
        if let keyLostAt {
            parts.append("without keyboard for \(Self.seconds(time - keyLostAt))")
        }
        parts.append(windows.isEmpty ? "other windows none" : "other windows " + windows.map {
            let box = $0.bounds
            return "\($0.owner) layer \($0.layer) at \(Int(box.minX)),\(Int(box.minY)) "
                + "size \(Int(box.width))x\(Int(box.height))"
        }.joined(separator: "; "))
        return "Gate input: " + parts.joined(separator: ", ")
    }

    private static func seconds(_ interval: TimeInterval) -> String {
        String(format: "%.1fs", interval)
    }
}

extension CoveringInputLog {
    /// Apps whose dialogs wait for an answer. Their windows are logged at any
    /// layer, because one below the gate is a dialog the person cannot see.
    static let dialogOwners: Set<String> = [
        "UserNotificationCenter", "SecurityAgent", "universalAccessAuthWarn",
        "CoreServicesUIAgent", "Problem Reporter"
    ]

    /// Other apps' windows at or above `level`, and system dialogs at any
    /// layer. Owner, layer and bounds need no Screen Recording permission.
    static func otherWindows(atOrAbove level: Int) -> [OtherWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
        return parse(
            list as? [[String: Any]] ?? [], atOrAbove: level,
            ownPID: ProcessInfo.processInfo.processIdentifier
        )
    }

    static func parse(
        _ list: [[String: Any]], atOrAbove level: Int, ownPID: pid_t
    ) -> [OtherWindow] {
        list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let layer = info[kCGWindowLayer as String] as? Int else { return nil }
            let owner = info[kCGWindowOwnerName as String] as? String ?? "pid \(pid)"
            guard layer >= level || dialogOwners.contains(owner) else { return nil }
            let bounds = (info[kCGWindowBounds as String] as? NSDictionary)
                .flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
            return OtherWindow(owner: owner, layer: layer, bounds: bounds)
        }
    }
}
