@testable import CurfewKit
import Foundation
import Testing

struct DaemonHandoffServiceTests {
    private final class Spy: @unchecked Sendable {
        var asked: [Bool] = []
        var handOffs = 0
        var discoveries = 0
    }

    private func service(
        spy: Spy,
        record: LockoutDeadlineRecord? = nil,
        shutdownIssued: Bool = false,
        replaced: Bool = true
    ) -> AuthenticatedDaemonService {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("handoff-service-\(UUID().uuidString)")
        return AuthenticatedDaemonService(
            store: PrivilegedDaemonStateStore(
                stateURL: directory.appendingPathComponent("state.json")
            ),
            readExternal: { _, _ in record },
            evaluate: { _, _, _, _ in shutdownIssued },
            discover: { spy.discoveries += 1 },
            shouldHandOff: { lockoutActive in
                spy.asked.append(lockoutActive)
                return replaced
            },
            handOff: { spy.handOffs += 1 }
        )
    }

    @Test("A replaced daemon hands off on its next pass and starts no more work")
    func handsOffWhenReplaced() async {
        let spy = Spy()
        let service = service(spy: spy)
        await service.tickNow()
        #expect(spy.asked == [false])
        #expect(spy.handOffs == 1)
        #expect(spy.discoveries == 0)
    }

    @Test("The handoff check learns that a lockout is active")
    func reportsActiveLockout() async {
        let spy = Spy()
        let now = Date()
        let record = LockoutDeadlineRecord(
            lockoutStartedAt: now,
            scheduledUnlockAt: now.addingTimeInterval(600),
            kind: .remoteCommand
        )
        await service(spy: spy, record: record, replaced: false).tickNow()
        #expect(spy.asked == [true])
        #expect(spy.handOffs == 0)
    }

    @Test("A pending shutdown keeps the daemon that can still cancel it")
    func pendingShutdownDefersHandoff() async {
        let spy = Spy()
        await service(spy: spy, shutdownIssued: true).tickNow()
        #expect(spy.asked.isEmpty)
        #expect(spy.handOffs == 0)
    }
}
