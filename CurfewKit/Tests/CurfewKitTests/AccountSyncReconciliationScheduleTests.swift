@testable import CurfewKit
import Testing

struct AccountSyncReconciliationScheduleTests {
    @Test("A hung commitment check does not block command or outbox reconciliation")
    func commitmentChecksAreIndependent() {
        var schedule = AccountSyncReconciliationSchedule()
        for channel in schedule.beginDue(at: .zero) where channel != .commitments {
            schedule.finish(channel, at: .zero, succeeded: true)
        }
        let due = schedule.beginDue(at: .seconds(60))
        #expect(due.contains(.commands))
        #expect(due.contains(.results))
        #expect(!due.contains(.commitments))
    }

    @Test(
        "Explicit network restoration allows reconciliation without waiting on old failure backoff"
    )
    func restoredNetworkResumesImmediately() {
        var schedule = AccountSyncReconciliationSchedule()
        _ = schedule.beginDue(at: .zero)
        schedule.finish(.commands, at: .zero, succeeded: false)
        schedule.resume(at: .seconds(1))
        #expect(schedule.beginDue(at: .seconds(1)) == [.commands])
    }

    @Test("Idle reconciliation has a bounded full-day protected-read budget")
    func idleBudget() {
        var schedule = AccountSyncReconciliationSchedule()
        var counts: [AccountSyncReconciliationSchedule.Channel: Int] = [:]
        for second in 0 ..< 86400 {
            let time = Duration.seconds(second)
            for channel in schedule.beginDue(at: time) {
                counts[channel, default: 0] += 1
                schedule.finish(channel, at: time, succeeded: true)
            }
        }
        #expect(counts[.commands] == 1440)
        #expect(counts[.overrides] == 288)
        #expect(counts[.wake] == 288)
        #expect(counts[.peers] == 288)
        // Empty result scans are local, not protected requests.
        #expect(counts[.results] == 5760)
    }

    @Test("A hung wake read cannot block command fallback")
    func independentChannels() {
        var schedule = AccountSyncReconciliationSchedule()
        for channel in schedule.beginDue(at: .zero) where channel != .wake {
            schedule.finish(channel, at: .zero, succeeded: true)
        }
        let due = schedule.beginDue(at: .seconds(60))
        #expect(due.contains(.commands))
        #expect(!due.contains(.wake))
    }

    @Test("Hint bursts coalesce in-flight work and remember one trailing reconciliation")
    func boundedHints() {
        var schedule = AccountSyncReconciliationSchedule()
        _ = schedule.beginDue(at: .zero)
        for _ in 0 ..< 1000 {
            schedule.invalidate(at: .seconds(1))
        }
        #expect(schedule.beginDue(at: .seconds(2)).isEmpty)
        schedule.finish(.commands, at: .seconds(3), succeeded: true)
        #expect(schedule.beginDue(at: .seconds(9)).isEmpty)
        #expect(schedule.beginDue(at: .seconds(10)) == [.commands])
        schedule.finish(.commands, at: .seconds(10), succeeded: true)
        #expect(schedule.beginDue(at: .seconds(11)).isEmpty)
    }

    @Test("A change the person is waiting on runs at once and adds one trailing run")
    func expeditedChannelSkipsSpacing() {
        var schedule = AccountSyncReconciliationSchedule()
        _ = schedule.beginDue(at: .zero)
        schedule.finish(.results, at: .zero, succeeded: true)
        schedule.expedite(.results, at: .seconds(1))
        #expect(schedule.beginDue(at: .seconds(1)) == [.results])
        schedule.expedite(.results, at: .seconds(1))
        schedule.expedite(.results, at: .seconds(1))
        #expect(schedule.beginDue(at: .seconds(1)).isEmpty)
        schedule.finish(.results, at: .seconds(2), succeeded: true)
        #expect(schedule.beginDue(at: .seconds(2)) == [.results])
        schedule.finish(.results, at: .seconds(3), succeeded: true)
        #expect(schedule.beginDue(at: .seconds(4)).isEmpty)
    }

    @Test("Expediting a failing channel still waits out its backoff")
    func expediteKeepsBackoff() {
        var schedule = AccountSyncReconciliationSchedule()
        _ = schedule.beginDue(at: .zero)
        schedule.finish(.settings, at: .zero, succeeded: false)
        schedule.expedite(.settings, at: .seconds(1))
        #expect(schedule.beginDue(at: .seconds(14)).isEmpty)
        #expect(schedule.beginDue(at: .seconds(15)) == [.settings])
    }

    @Test("A hint names the kind of record that changed, and anything else names none")
    func hintNamespace() {
        let message = #"{"cursor":7,"event":{"kind":"encrypted_record","namespace":"campaigns"}}"#
        #expect(AccountSyncHint(message: message).namespace == "campaigns")
        #expect(AccountSyncHint(message: #"{"event":{"kind":"wake_status"}}"#).namespace == nil)
        #expect(AccountSyncHint(message: "ready").namespace == nil)
    }

    @Test("Repeated hints cannot defeat failure backoff")
    func failedHintBackoff() {
        var schedule = AccountSyncReconciliationSchedule()
        _ = schedule.beginDue(at: .zero)
        schedule.finish(.commands, at: .zero, succeeded: false)
        schedule.invalidate(at: .seconds(1))
        #expect(schedule.beginDue(at: .seconds(10)).isEmpty)
        #expect(schedule.beginDue(at: .seconds(15)) == [.commands])
        schedule.finish(.commands, at: .seconds(15), succeeded: false)
        schedule.invalidate(at: .seconds(16))
        #expect(schedule.beginDue(at: .seconds(44)).isEmpty)
        #expect(schedule.beginDue(at: .seconds(45)) == [.commands])
    }
}
