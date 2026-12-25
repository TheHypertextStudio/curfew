import AppKit
@testable import Curfew
import Foundation
import Testing

/// Holding Escape is the way out of a gate, so it must fire on a full hold,
/// never on a tap, and never in place of the night's override.
@MainActor
struct EscapeHoldTests {
    @MainActor
    private final class Clock {
        var pending: [@MainActor () -> Void] = []
        var held = 0
        var isGate = true

        func finish() {
            let due = pending
            pending = []
            due.forEach { $0() }
        }
    }

    private func makeHold(_ clock: Clock) -> EscapeHold {
        EscapeHold(
            schedule: { _, run in clock.pending.append(run) },
            isAvailable: { clock.isGate },
            onHeld: { clock.held += 1 }
        )
    }

    private func key(_ type: NSEvent.EventType, code: UInt16 = 53) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}",
            isARepeat: false, keyCode: code
        ))
    }

    @Test("Holding Escape leaves once, however often the key repeats")
    func holdLeavesOnce() throws {
        let clock = Clock()
        let hold = makeHold(clock)
        for _ in 0 ..< 5 {
            #expect(try hold.handle(key(.keyDown)))
        }
        #expect(clock.pending.count == 1)
        clock.finish()
        #expect(clock.held == 1)
    }

    @Test("A tap does nothing, and does not shorten the next hold")
    func tapDoesNothing() throws {
        let clock = Clock()
        let hold = makeHold(clock)
        #expect(try hold.handle(key(.keyDown)))
        #expect(try hold.handle(key(.keyUp)))
        #expect(try hold.handle(key(.keyDown)))
        let first = clock.pending.removeFirst()
        first()
        #expect(clock.held == 0)
        clock.finish()
        #expect(clock.held == 1)
    }

    @Test("Losing the keyboard cancels the hold")
    func cancelStopsHold() throws {
        let clock = Clock()
        let hold = makeHold(clock)
        #expect(try hold.handle(key(.keyDown)))
        hold.cancel()
        clock.finish()
        #expect(clock.held == 0)
    }

    @Test("Other keys, and Escape during the night, pass through")
    func otherKeysPass() throws {
        let clock = Clock()
        let hold = makeHold(clock)
        #expect(try !hold.handle(key(.keyDown, code: 36)))
        clock.isGate = false
        #expect(try !hold.handle(key(.keyDown)))
        clock.finish()
        #expect(clock.held == 0)
    }
}
