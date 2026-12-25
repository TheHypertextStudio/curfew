import AppKit

/// Holding Escape leaves the morning screen, whatever state its views are in.
///
/// The panel feeds it raw key events before SwiftUI sees them, so it works
/// even when no button or field on the screen responds. Letting go early, or
/// losing the keyboard, cancels the hold.
@MainActor
final class EscapeHold {
    /// Long enough that Escape pressed by habit does nothing.
    nonisolated static let duration: TimeInterval = 2
    static let escapeKeyCode: UInt16 = 53

    private let schedule: (TimeInterval, @escaping @MainActor () -> Void) -> Void
    private let isAvailable: () -> Bool
    private let onHeld: () -> Void
    private var generation = 0
    private(set) var isHolding = false

    init(
        schedule: @escaping (TimeInterval, @escaping @MainActor () -> Void) -> Void = EscapeHold
            .afterDelay,
        isAvailable: @escaping () -> Bool = { true },
        onHeld: @escaping () -> Void
    ) {
        self.schedule = schedule
        self.isAvailable = isAvailable
        self.onHeld = onHeld
    }

    static func afterDelay(
        _ delay: TimeInterval, _ run: @escaping @MainActor () -> Void
    ) {
        // A timer, because work queued on the main queue waits while an alert
        // that was itself opened from that queue is up.
        let timer = Timer(timeInterval: delay, repeats: false) { _ in
            MainActor.assumeIsolated { run() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Returns true when the event was Escape on a screen that can be left, so
    /// the window drops it instead of beeping on every repeat.
    func handle(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown || event.type == .keyUp,
              event.keyCode == Self.escapeKeyCode, isAvailable() else { return false }
        if event.type == .keyDown {
            press()
        } else {
            cancel()
        }
        return true
    }

    /// Key repeat while holding is ignored.
    private func press() {
        guard !isHolding else { return }
        isHolding = true
        generation += 1
        let started = generation
        schedule(Self.duration) { [weak self] in
            guard let self, isHolding, generation == started else { return }
            isHolding = false
            if isAvailable() {
                onHeld()
            }
        }
    }

    func cancel() {
        isHolding = false
        generation += 1
    }
}
