import AppKit
import CurfewKit
import SwiftUI

// MARK: Account

/// The first screen: one line on what an account carries, the sign-in's live
/// state, and a licence key that unlocks Curfew Plus as soon as it is pasted.
/// The buttons (Sign in, Use on this Mac only) are the scaffold's.
struct GettingStartedAccountContent: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.setupMetrics) private var metrics
    let account: AccountEnrollmentController
    let isSignedIn: Bool
    let onSignedIn: (AccountDeviceEnrollment) -> Void
    @State private var showsKey = false
    @State private var key = ""
    @FocusState private var keyFocused: Bool

    private var isSigningIn: Bool {
        switch account.state {
        case .signingIn, .connectingDevice: true
        default: false
        }
    }

    private var line: String {
        if isSignedIn {
            return GettingStartedCopy.accountSignedIn
        }
        if case .failed = account.state {
            return GettingStartedCopy.accountFailed
        }
        return GettingStartedCopy.accountLine
    }

    var body: some View {
        VStack(spacing: GettingStartedLayout.spacing16) {
            Text(line)
                .setupBody(metrics.body)
                .contentTransition(.opacity)
            ZStack {
                if isSigningIn {
                    HStack(spacing: GettingStartedLayout.spacing8) {
                        ProgressView().controlSize(.small)
                        Button("Cancel") { account.cancelSignIn() }
                            .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
                            .accessibilityLabel("Cancel sign in")
                    }
                    .transition(.opacity)
                } else if model.licenseGate.isPlusUnlocked {
                    GettingStartedStatus(text: GettingStartedCopy.licenceActive, done: true)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                } else if showsKey {
                    keyField.transition(.opacity)
                } else {
                    Button(GettingStartedCopy.haveLicenceKey) {
                        withAnimation(.snappy(duration: 0.25)) { showsKey = true }
                        keyFocused = true
                    }
                    .buttonStyle(.plain)
                    .sundownFont(.body, size: metrics.small)
                    .underline()
                    .transition(.opacity)
                }
            }
            .frame(height: 64)
            .animation(.spring(duration: 0.4, bounce: 0.15), value: isSigningIn)
            .animation(
                .spring(duration: 0.4, bounce: 0.15),
                value: model.licenseGate.isPlusUnlocked
            )
        }
        .background { GettingStartedWindowReader { account.presentationWindow = $0 } }
        .onChange(of: account.state) { _, state in
            switch state {
            case .ready(let enrollment):
                onSignedIn(enrollment)
            case .finishDeviceConnection, .finishDeviceRegistration, .finishRecoverySetup,
                 .saveRecoveryKey, .enterRecoveryKey:
                // The remaining account steps (a recovery key and the like)
                // live in Settings, which resumes from the saved checkpoint.
                model.settingsDestination = .account
                model.openSettings()
            default:
                break
            }
        }
    }

    private var keyField: some View {
        VStack(spacing: GettingStartedLayout.spacing4) {
            TextField(GettingStartedCopy.licenceKeyPlaceholder, text: $key)
                .textFieldStyle(.plain)
                .sundownFont(.body, size: metrics.small)
                .multilineTextAlignment(.center)
                .padding(.horizontal, GettingStartedLayout.spacing12)
                .frame(width: 360, height: 34)
                .background(
                    GettingStartedPalette.ink.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: GettingStartedLayout.controlRadius)
                )
                .focused($keyFocused)
                .onSubmit { activate(showingErrors: true) }
                .onChange(of: key) { _, value in
                    // A pasted key arrives all at once; activate it without a
                    // button. Typing waits for Return.
                    if value.count > 40 {
                        activate(showingErrors: false)
                    }
                }
                .accessibilityLabel(GettingStartedCopy.licenceKeyPlaceholder)
            Text(model.licenseActivation.error ?? " ")
                .sundownFont(.body, size: metrics.small)
                .opacity(model.licenseActivation.error == nil ? 0 : 1)
        }
    }

    private func activate(showingErrors: Bool) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !model.isDemoSession else { return }
        model.licenseActivation.activateManually(trimmed)
        if !showingErrors, !model.licenseGate.isPlusUnlocked {
            // A half-pasted key is not a mistake yet.
            model.licenseActivation.cancel()
        }
    }
}

// MARK: Pitch

/// What Curfew does: three lines, each with its symbol.
struct GettingStartedPitchContent: View {
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: GettingStartedLayout.spacing16) {
            ForEach(GettingStartedCopy.pitchLines, id: \.text) { line in
                HStack(spacing: GettingStartedLayout.spacing16) {
                    Image(systemName: line.symbol)
                        .font(.system(size: metrics.body * 1.3, weight: .regular))
                        .frame(width: metrics.body * 2)
                        .accessibilityHidden(true)
                    Text(line.text)
                        .sundownFont(.body, size: metrics.body)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Pattern

/// Every night, later on weekends, or picked nights: three chips, one chosen.
struct GettingStartedPatternPicker: View {
    @Binding var draft: SetupScheduleDraft

    var body: some View {
        HStack(spacing: GettingStartedLayout.spacing8) {
            ForEach(SetupSchedulePattern.allCases) { pattern in
                Toggle(isOn: Binding(
                    get: { draft.pattern == pattern },
                    set: { isOn in
                        guard isOn else { return }
                        withAnimation(.snappy(duration: 0.3)) {
                            draft = draft.with(pattern: pattern)
                        }
                    }
                )) {
                    Text(pattern.label).padding(.horizontal, GettingStartedLayout.spacing8)
                }
                .toggleStyle(GettingStartedChipStyle())
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Nights")
    }
}

/// One time or, when weekends differ, two smaller ones side by side with
/// their labels. Shared by bedtime and Sunrise.
struct GettingStartedTimePair: View {
    @Binding var draft: SetupScheduleDraft
    let weekdayField: SetupScheduleDraft.Field
    let weekendField: SetupScheduleDraft.Field
    let label: String
    let weekdayLabel: String
    let weekendLabel: String
    /// How large the single time is drawn; Sunrise shares its screen with
    /// the morning questions, so it draws the time smaller.
    var scale: CGFloat = 1
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        if draft.pattern == .weekendsDiffer {
            HStack(alignment: .top, spacing: GettingStartedLayout.spacing40) {
                labelled(weekdayLabel, field: weekdayField)
                labelled(weekendLabel, field: weekendField)
            }
            .transition(.opacity)
        } else {
            GettingStartedTimeControl(
                draft: $draft,
                field: weekdayField,
                label: label,
                scale: scale
            )
            .transition(.opacity)
        }
    }

    private func labelled(_ text: String, field: SetupScheduleDraft.Field) -> some View {
        VStack(spacing: GettingStartedLayout.spacing4) {
            GettingStartedTimeControl(draft: $draft, field: field, label: text, scale: 0.55)
            Text(text).sundownFont(.body, size: metrics.small)
        }
    }
}

// MARK: Schedule

/// When the day ends: the pattern, then the time or times, then the nights
/// when they are picked by hand.
struct GettingStartedScheduleContent: View {
    @Binding var draft: SetupScheduleDraft
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        VStack(spacing: GettingStartedLayout.spacing12) {
            GettingStartedPatternPicker(draft: $draft)
            GettingStartedTimePair(
                draft: $draft, weekdayField: .curfew, weekendField: .weekendCurfew,
                label: GettingStartedCopy.curfewLabel,
                weekdayLabel: GettingStartedCopy.weeknightsLabel,
                weekendLabel: GettingStartedCopy.weekendLabel
            )
            if draft.pattern == .pickNights {
                GettingStartedDayChips(draft: $draft)
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.3), value: draft.pattern)
    }
}

/// The seven nights as chips, in the locale's order.
struct GettingStartedDayChips: View {
    @Binding var draft: SetupScheduleDraft
    @Environment(\.setupMetrics) private var metrics

    private var calendar: Calendar {
        .current
    }

    private var orderedDays: [Weekday] {
        let first = calendar.firstWeekday
        return (0 ..< 7).compactMap { Weekday(rawValue: (first - 1 + $0) % 7 + 1) }
    }

    var body: some View {
        VStack(spacing: GettingStartedLayout.spacing4) {
            HStack(spacing: GettingStartedLayout.spacing8) {
                ForEach(orderedDays) { day in
                    Toggle(isOn: binding(for: day)) {
                        Text(calendar.veryShortWeekdaySymbols[day.rawValue - 1])
                    }
                    .toggleStyle(GettingStartedChipStyle())
                    .accessibilityLabel(calendar.weekdaySymbols[day.rawValue - 1])
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(GettingStartedCopy.daysLabel)
            Text(GettingStartedCopy.pickADay)
                .sundownFont(.body, size: metrics.small)
                .opacity(draft.workingDays.isEmpty ? 1 : 0)
                .accessibilityHidden(!draft.workingDays.isEmpty)
        }
    }

    private func binding(for day: Weekday) -> Binding<Bool> {
        Binding(
            get: { draft.workingDays.contains(day) },
            set: { isOn in
                if isOn {
                    draft.workingDays.insert(day)
                } else {
                    draft.workingDays.remove(day)
                }
            }
        )
    }
}
