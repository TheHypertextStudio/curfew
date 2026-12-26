import CurfewKit
import Foundation

/// One morning unlock opens every device on the account. This Mac says when
/// its Sunrise gate is answered or left, and closes the gate when another
/// device says the same.
///
/// A release covers the morning only. The night lock keeps its own end, so a
/// phone unlocked before this Mac's curfew ends does not shorten the night. The
/// gate then stays away when the night is over.
@MainActor
extension CurfewAppModel {
    /// How far two devices' clocks may disagree.
    private static let morningReleaseClockSkew: TimeInterval = 120

    func publishMorningRelease(_ kind: MorningRelease.Kind) {
        guard !isDemoSession, let enrollment = settings.accountSync.enrollment else { return }
        accountSyncEngine.publishMorningRelease(
            MorningRelease(releasedAt: currentTime, kind: kind), enrollment: enrollment
        )
    }

    func acceptMorningReleases(_ releases: [MorningRelease]) {
        guard !isDemoSession else { return }
        // A sync read lands between ticks, and after sleep the last tick can
        // be from yesterday.
        currentTime = enforcementClock()
        guard let release = releases.map(\.releasedAt).filter({ opensThisMorning($0) }).max()
        else { return }
        reflectionState.morningReleasedAt = release
        guard reflectionState.isDaybreakPresented else { return }
        saveTypedSunriseAnswers()
        resolveReflectionGate(.morning)
    }

    /// Shares unlocks over the local network too, for when the internet is down.
    func updateNearbyUnlock() {
        guard !isDemoSession, let enrollment = settings.accountSync.enrollment else { return }
        accountSyncEngine.updateNearbyUnlock(
            NearbyUnlockSchedule(
                morningStartedAt: reflectionState.scheduledInterval?.end,
                isMorningScreenUp: reflectionState.isDaybreakPresented
            ),
            mayAskForAccess: !isEnforcingLockout && !shouldPresentRestScreen,
            deviceID: enrollment.deviceID
        )
    }

    /// Keeps what the person had typed when another device closes the gate.
    private func saveTypedSunriseAnswers() {
        let answers = typedSunriseAnswers()
        guard !answers.isEmpty else { return }
        recordAndPublish(Reflection(timestamp: currentTime, gate: .morning, answers: answers))
        activityRecorder.recordReflectionRecorded(gate: .morning, at: currentTime)
    }

    /// Whether another device already opened this morning.
    var isMorningOpenElsewhere: Bool {
        reflectionState.morningReleasedAt.map { opensThisMorning($0) } ?? false
    }

    /// Today's release, made after the last night began. The night check keeps
    /// something released before a lock that starts after midnight from
    /// opening the morning that follows.
    private func opensThisMorning(_ releasedAt: Date) -> Bool {
        guard Calendar.current.isDate(releasedAt, inSameDayAs: currentTime),
              releasedAt <= currentTime.addingTimeInterval(Self.morningReleaseClockSkew)
        else { return false }
        guard let night = reflectionState.scheduledInterval, night.start <= currentTime
        else { return true }
        return releasedAt >= night.start
    }
}
