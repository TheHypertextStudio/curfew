import CurfewKit
import SwiftUI

#if DEBUG
    extension GettingStartedView {
        /// Capture builds only: with `CURFEW_DEMO_SETUP_WALKTHROUGH=1` the demo
        /// fixture walks through setup by itself, so the whole first run can be
        /// recorded without a pointer or focus. The fixture already trusts
        /// Accessibility and never arms enforcement.
        func runCaptureWalkthrough() async {
            let environment = ProcessInfo.processInfo.environment
            guard model.isDemoSession, isLive,
                  environment["CURFEW_DEMO_SETUP_WALKTHROUGH"] == "1" else { return }
            await SetupCaptureCue.shared.waitForRecorder()
            await walkToCommit()
            await walkAfterCommit()
            await pause(3.4)
            mark()
            SetupCaptureCue.shared.finish()
        }

        /// Names the settled screen in the recording, so its still can be taken.
        private func mark() {
            SetupCaptureCue.shared.beat("\(flow.currentStep)")
        }

        private func pause(_ seconds: Double) async {
            try? await Task.sleep(for: .seconds(seconds))
        }

        private func nudge(_ field: SetupScheduleDraft.Field, by minutes: Int) async {
            for _ in 0 ..< 2 {
                withAnimation(.snappy(duration: 0.25)) {
                    draft = draftBinding.wrappedValue.adjusting(field, by: minutes)
                }
                await pause(0.6)
            }
        }

        /// Sign-in through permission, where setup commits.
        private func walkToCommit() async {
            await pause(2.4)
            mark()
            leaveAccount()
            await pause(SetupSky.Intro.duration + 2.5)
            mark()
            change { flow.begin() }
            await pause(3.4)
            mark()
            change { flow.advance() }
            await pause(3.4)
            await nudge(.curfew, by: 15)
            withAnimation(.snappy(duration: 0.3)) {
                draft = draftBinding.wrappedValue.with(pattern: .weekendsDiffer)
            }
            await pause(1.6)
            await nudge(.weekendCurfew, by: 15)
            await pause(0.8)
            model.applySetupSchedule(draftBinding.wrappedValue)
            mark()
            change { flow.chooseSchedule(.weeklySchedule) }
            await pause(2.4)
            withAnimation {
                model.applyReflectionPreset(ReflectionPreset.evening[2], gate: .evening)
            }
            await pause(2.4)
            mark()
            change { flow.advance() }
            await pause(3.4)
            await nudge(.unlock, by: -15)
            await pause(1.4)
            model.applySetupSchedule(draftBinding.wrappedValue)
            mark()
            change { flow.advance() }
            await pause(2.6)
            mark()
            // The walkthrough runs at any hour, so it never stops at the locks-right-away question.
            continueFromPermissions(confirmedImmediateLock: true, showsGrant: true)
            await pause(3.4)
        }

        /// Warnings through the ready screen.
        private func walkAfterCommit() async {
            withAnimation { model.applyWarningPreset(WarningPreset.all[0]) }
            await pause(2.4)
            mark()
            change { flow.advance() }
            await pause(2.4)
            notificationStatus = .allowed
            await pause(1.4)
            model.installDemoHelper()
            await pause(1.4)
            mark()
            change { flow.advance() }
            await pause(3.4)
            mark()
            change { flow.advance() }
            await pause(3.4)
            mark()
            change { flow.advance() }
        }
    }
#endif
