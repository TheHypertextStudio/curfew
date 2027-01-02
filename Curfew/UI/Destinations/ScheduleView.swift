import CurfewKit
import SwiftUI

/// "Schedule" workspace destination — the weekly lock/unlock editor.
///
/// Promoted out of the Settings window into a first-class destination: the
/// schedule is the core creative act of the app (you decide your horizon
/// while you're thinking clearly), and first-run onboarding reuses this same
/// editor inline.
///
/// The scrollable body is split into ``ScheduleContent`` so the snapshot
/// capture tier can render it off-screen (`ImageRenderer` doesn't render
/// `ScrollView` content).
struct ScheduleView: View {
    /// Shared app model, forwarded to the content via the environment.
    @Environment(CurfewAppModel.self) private var model

    /// Scrolling wrapper around ``ScheduleContent``.
    var body: some View {
        ScrollView {
            ScheduleContent()
                .environment(model)
        }
        // A calm, opaque adaptive canvas. Schedule is a utility surface — the
        // living sky belongs on Today, not stretched behind the editor where it
        // crushes legibility. The canvas extends under the title bar and the
        // scroller so nothing peeks through at the edges.
        .background(CurfewTheme.canvas.ignoresSafeArea())
    }
}

/// The scrollable column of ``ScheduleView`` — presets, the seven-day editor
/// (one ``DayRuleRow`` per weekday), and the pending-change notice for edits
/// still inside their anti-bypass cooldown.
struct ScheduleContent: View {
    /// Shared app model — schedule reads/writes round-trip through it so the
    /// anti-bypass policy engine stays the single mutation entry point.
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingImmediateLockConfirmation = false

    /// Padded column of schedule panels.
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.schedulePersistenceError != nil {
                Label(
                    "Schedule changes can't be saved right now. Quit and reopen Curfew.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(CurfewTypography.body(14))
                .foregroundStyle(CurfewTheme.warning)
                .transition(.opacity)
            }
            if model.settings.hasCompletedInitialSetup, !model.automaticScheduleEnabled {
                automaticScheduleOffPanel
                    .transition(.opacity)
            }
            presetsPanel.disabled(model.schedulePersistenceError != nil)
            // A queued schedule change (anti-bypass cooldown) is high-priority —
            // surface it directly under the presets, not buried beneath the
            // seven-day editor where the user has to scroll to find it. The
            // applied-confirmation is a model-owned transient (survives
            // navigation, single auto-dismiss), not local view state.
            if let pending = model.pendingScheduleDescription {
                pendingChangePanel(message: pending)
                    .transition(.opacity)
            } else if model.scheduleChangeJustApplied {
                appliedConfirmationPanel
            }
            weeklySchedulePanel.disabled(model.schedulePersistenceError != nil)
        }
        .padding(24)
        .frame(maxWidth: 900, alignment: .leading)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.scheduleChangeJustApplied
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.schedulePersistenceError != nil
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.automaticScheduleEnabled
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.pendingScheduleDescription
        )
        .alert(
            ScheduleSurfaceCopy.immediateLockTitle,
            isPresented: $showingImmediateLockConfirmation
        ) {
            Button(ScheduleSurfaceCopy.immediateLockConfirm, role: .destructive) {
                model.enableAutomaticSchedule(confirmedImmediateLock: true)
            }
            Button(ScheduleSurfaceCopy.immediateLockCancel, role: .cancel) {}
        } message: {
            Text(ScheduleSurfaceCopy.immediateLockBody)
        }
    }

    private var automaticScheduleOffPanel: some View {
        CurfewPanel {
            CurfewSectionTitle(title: ScheduleSurfaceCopy.scheduleOffTitle)
            if model.state.phase == .locked, let unlock = model.state.unlockDate {
                Text(ScheduleSurfaceCopy.lockedUntil(
                    unlock.formatted(date: .omitted, time: .shortened)
                ))
                .font(CurfewTypography.body(13))
                .foregroundStyle(CurfewTheme.warning)
                .transition(.opacity)
            }
            if model.settings.pendingScheduleChange != nil {
                Text(ScheduleSurfaceCopy.pendingBeforeTurningOn)
                    .font(CurfewTypography.body(13))
                    .foregroundStyle(CurfewTheme.warning)
                    .transition(.opacity)
            }
            Button(ScheduleSurfaceCopy.turnOnSchedule) {
                if model.enableAutomaticSchedule() == .requiresImmediateLockConfirmation {
                    showingImmediateLockConfirmation = true
                }
            }
            .buttonStyle(CurfewSecondaryButtonStyle())
            .disabled(
                model.settings.pendingScheduleChange != nil || model
                    .schedulePersistenceError != nil
            )
        }
    }

    /// One-click preset selector (9 to 5, Startup hours, Half day). Acts
    /// as the "start from a baseline" shortcut so users aren't forced to
    /// build a seven-day schedule from scratch.
    private var presetsPanel: some View {
        CurfewPanel {
            Text("Presets")
                .font(CurfewTypography.title(16))
                .foregroundStyle(CurfewTheme.ink)

            HStack(spacing: 10) {
                ForEach(SchedulePreset.allCases) { preset in
                    Button(preset.rawValue) {
                        model.applyPreset(preset)
                    }
                    .buttonStyle(CurfewSecondaryButtonStyle())
                }
            }
        }
    }

    /// Seven-row editor, one row per `Weekday`. Each row uses `DayRuleRow`
    /// to expose lock/unlock time pickers and a "day off" toggle. Summary
    /// sentence at the bottom pulls from the model so it reflects either
    /// the live schedule or a pending-but-not-effective change.
    private var weeklySchedulePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            weeklyScheduleBox
            // Live status for the whole week sits under the box as its footer.
            Text(model.scheduleSummarySentence)
                .font(CurfewTypography.body(12))
                .foregroundStyle(CurfewTheme.mutedInk)
                // Matches `CurfewPanel`'s content inset so the footer lines up.
                .padding(.horizontal, 18)
        }
    }

    private var weeklyScheduleBox: some View {
        CurfewPanel {
            CurfewSectionTitle(
                title: "Weekly schedule",
                subtitle: ScheduleSurfaceCopy.weeklyScheduleSubtitle
            )

            VStack(alignment: .leading, spacing: 10) {
                ForEach(Weekday.allCases) { weekday in
                    DayRuleRow(weekday: weekday)
                    if weekday != Weekday.allCases.last {
                        Divider()
                    }
                }
            }

            Divider()

            ScheduleLockRuleControl()
        }
    }

    /// Warning banner shown when the user has queued a schedule change that
    /// will take effect later (weaker edits are held for 24h to prevent
    /// impulsive bypass; stricter edits may take effect next day).
    private func pendingChangePanel(message: String) -> some View {
        CurfewPanel {
            CurfewSectionTitle(title: "Waiting to apply")
            Text(message)
                .font(CurfewTypography.body(14))
                .foregroundStyle(CurfewTheme.warning)
        }
    }

    /// Brief confirmation shown when a pending change leaves the cooldown and
    /// takes effect, so the user knows their edit is now live.
    private var appliedConfirmationPanel: some View {
        CurfewPanel {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(CurfewTheme.accent)
                Text("Schedule change applied.")
                    .font(CurfewTypography.body(14))
                    .foregroundStyle(CurfewTheme.ink)
            }
        }
        .transition(.opacity)
    }
}
