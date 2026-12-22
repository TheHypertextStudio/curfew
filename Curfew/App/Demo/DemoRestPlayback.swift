#if DEBUG
    import CurfewKit
    import Foundation

    struct DemoRestClock {
        let wallStart: Date
        let sceneStart: Date
    }

    @MainActor
    extension CurfewAppModel {
        /// Isolated rest scenes. This never runs the enforcement tick, requests
        /// system permissions, or changes physical display power.
        ///
        /// With a `clock`, the scene shows that moment of the night the demo's
        /// own schedule sets around it, instead of a fixed one.
        func applyDemoRestState(_ review: DemoReviewState, clock: Date? = nil) {
            guard isDemoSession else { return }
            let calendar = Calendar.current
            let midnight = calendar.startOfDay(for: currentTime)
            let isMorning = review == .restMorning
            let isAfterUnlock = isMorning || review == .restEvening
            var lock = midnight.addingTimeInterval(22 * 3600)
            var unlock = lock.addingTimeInterval(9 * 3600)
            if let clock, let night = Self.demoNight(
                around: clock, in: settings.schedule, calendar: calendar
            ) {
                (lock, unlock) = night
                currentTime = clock
            } else {
                currentTime = isAfterUnlock ? unlock.addingTimeInterval(60)
                    : midnight.addingTimeInterval(24 * 3600 - 2)
            }
            reflectionState.demoRestClock = DemoRestClock(
                wallStart: Date(),
                sceneStart: currentTime
            )
            reflectionState.eveningLockDate = lock
            reflectionState.scheduledInterval = DateInterval(start: lock, end: unlock)
            state = CurfewEvaluation(
                phase: isAfterUnlock ? .working : .locked, warningStage: .none,
                minutesRemaining: 0, canRequestExtension: false,
                lockDate: lock, unlockDate: unlock
            )
            reflectionState.isEveningReflectionPending =
                review == .restContinuity || review == .restEvening
            // The continuity scene stands for a Mac whose screen saver handoff
            // is allowed, so the lock offers "Start the screen saver" once the
            // close-out is resolved. Demo sessions never work out the decision.
            restRuntime.handoff.decision = review == .restContinuity
                ? .handOff(.curfew) : .stay(nil)
            if isMorning {
                prepareSunriseGate(pages: currentSunrisePages())
            }
            reflectionState.isDaybreakPresented = isMorning
            let prompt = ReflectionPrompt(
                text: "What would you like to leave here for tomorrow?",
                kind: .text
            )
            reflectionState.eveningDraft = ReflectionDraft(
                prompts: clock == nil ? [prompt] : reflectionConfiguration.eveningPrompts
            )
            // Last night's close-out only carries past the unlock once
            // something was written in it.
            if review == .restEvening {
                reflectionState.eveningDraft.values[prompt.id] = .text("Finish the release notes")
            }
        }

        /// The latest scheduled night that began at or before `date`.
        static func demoNight(
            around date: Date, in schedule: WeeklySchedule, calendar: Calendar
        ) -> (lock: Date, unlock: Date)? {
            (1 ... 7).lazy.compactMap { days -> (lock: Date, unlock: Date)? in
                guard let start = calendar.date(byAdding: .day, value: -days, to: date),
                      let night = nextCurfew(in: schedule, after: start, calendar: calendar),
                      night.lock <= date else { return nil }
                return night
            }.first
        }

        /// The last minutes before curfew: the dim deepening and the notice up.
        func applyDemoDuskState() {
            guard isDemoSession else { return }
            state = CurfewEvaluation(
                phase: .warning, warningStage: .fiveMinutes,
                minutesRemaining: 4, canRequestExtension: false,
                lockDate: currentTime.addingTimeInterval(4 * 60),
                unlockDate: currentTime.addingTimeInterval(9 * 3600)
            )
        }

        /// Samples real elapsed time after physical wake, while retaining the
        /// synthetic occurrence and draft. This never polls or starts enforcement.
        func refreshDemoRestClock(at now: Date = Date()) {
            guard isDemoSession, let clock = reflectionState.demoRestClock else { return }
            let previous = currentTime
            currentTime = clock.sceneStart.addingTimeInterval(max(
                0,
                now.timeIntervalSince(clock.wallStart)
            ))
            if !Calendar.current.isDate(previous, inSameDayAs: currentTime) {
                resetReflectionGatesForNewDay()
            }
            curfewStage.follow(self)
        }

        /// A finite synthetic clock for typing-through-midnight acceptance.
        /// It is enabled only by this named unsigned Debug fixture.
        func playDemoRestClock() {
            guard isDemoSession,
                  [.restContinuity, .restHold].contains(DemoReviewState.current) else { return }
            let ticks = DemoReviewState.current == .restHold ? 60 : 20
            Task { @MainActor [weak self] in
                for _ in 0 ..< ticks {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard let self else { return }
                    refreshDemoRestClock()
                }
            }
        }
    }

#endif
