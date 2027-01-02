import CurfewKit
import SwiftUI

/// How setup asks when this Mac is locked. To ask it another way, replace the
/// view here: it only reads and changes a ``SetupScheduleDraft``, and it gets
/// the whole sky above setup's horizon to draw on.
struct SetupSchedulePicker: View {
    @Binding var draft: SetupScheduleDraft

    var body: some View {
        SetupScheduleWeek(draft: $draft)
    }
}

/// How the nights relate, as three chips with one chosen.
struct SetupPatternChips: View {
    @Binding var draft: SetupScheduleDraft

    var body: some View {
        SetupChips(
            options: SetupSchedulePattern.allCases, selected: draft.pattern.id,
            label: GettingStartedCopy.nightsLabel, title: \.label
        ) { draft = draft.with(pattern: $0) }
    }
}

/// Seven nights on one line of hours. A bar runs from curfew to the unlock the
/// next morning; either end can be dragged, and a night's name turns it off.
private struct SetupScheduleWeek: View {
    @Binding var draft: SetupScheduleDraft
    @Environment(\.setupMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let unit = metrics.unit
        ZStack(alignment: .topLeading) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                HStack(spacing: 8 * unit) {
                    SetupNightToggle(row: row) { change { draft = draft.toggling(row.day) } }
                        .frame(width: 88 * unit)
                    SetupNightTrack(row: row, draft: $draft)
                        .frame(width: 728 * unit, height: 28 * unit)
                }
                .frame(height: 34 * unit)
                .offset(x: 48 * unit, y: (54 + 37 * CGFloat(index)) * unit)
            }
            hours
        }
        .frame(width: 920 * unit, height: 370 * unit, alignment: .topLeading)
    }

    private var rows: [SetupWeekRow] {
        SetupWeekRow.rows(for: draft, firstWeekday: Calendar.current.firstWeekday)
    }

    private var hours: some View {
        let unit = metrics.unit
        let marks = draft.axis.marks
        return ForEach(marks, id: \.self) { mark in
            // The first and last hour stay inside the ends of the track.
            let isFirst = mark == marks.first
            let isLast = mark == marks.last
            let place = 144 + 728 * draft.axis.position(of: mark)
            Text(SetupClock.hour(minutes: mark))
                .sundownFont(.label, size: metrics.small)
                .monospacedDigit()
                .frame(
                    width: 80 * unit,
                    alignment: isFirst ? .leading : isLast ? .trailing : .center
                )
                .offset(x: (place - (isFirst ? 0 : isLast ? 80 : 40)) * unit, y: 322 * unit)
        }
        .foregroundStyle(GettingStartedPalette.quietInk)
        .accessibilityHidden(true)
    }

    private func change(_ update: () -> Void) {
        withAnimation(CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion), update)
    }
}

/// A night's name. Pressing it turns the lock on or off for that night.
private struct SetupNightToggle: View {
    let row: SetupWeekRow
    let toggle: () -> Void
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        let name = Calendar.current.weekdaySymbols[row.day.rawValue - 1]
        Button(action: toggle) {
            Text(name)
                .sundownFont(.button, size: metrics.small)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(
                    row.night.locks ? GettingStartedPalette.ink : GettingStartedPalette.quietInk
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(
            row.night.locks
                ? String(
                    localized: "Leave \(name) unlocked",
                    comment: "Tooltip that turns a night off. The argument is a weekday."
                )
                : String(
                    localized: "Lock on \(name)",
                    comment: "Tooltip that turns a night on. The argument is a weekday."
                )
        )
        .accessibilityLabel(name)
        .accessibilityValue(
            row.night.locks
                ? String(localized: "Locks", comment: "VoiceOver value of a night that locks.")
                : String(localized: "Off", comment: "VoiceOver value of a night that is off.")
        )
        .accessibilityAddTraits(row.night.locks ? [.isToggle, .isSelected] : .isToggle)
    }
}

/// One night's hours, with the bar and its two ends.
private struct SetupNightTrack: View {
    let row: SetupWeekRow
    @Binding var draft: SetupScheduleDraft
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let shape = RoundedRectangle(cornerRadius: GettingStartedLayout.controlRadius)
            let start = width * draft.axis.position(of: row.night.lock)
            let end = width * draft.axis.position(of: row.night.unlock)
            shape.fill(GettingStartedPalette.ink.opacity(0.06))
            if row.night.locks {
                ZStack {
                    shape.fill(GettingStartedPalette.ink)
                    HStack(spacing: 0) {
                        if row.showsLock {
                            Text(SetupClock.time(minutes: row.night.lock))
                        }
                        Spacer(minLength: 0)
                        if row.showsUnlock {
                            Text(SetupClock.time(minutes: row.night.unlock))
                        }
                    }
                    .sundownFont(.button, size: metrics.small)
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(SundownPalette.nightSky)
                    .padding(.horizontal, 14 * metrics.unit)
                    .accessibilityHidden(true)
                    HStack(spacing: 0) {
                        SetupNightHandle(row: row, edge: .lock, trackWidth: width, draft: $draft)
                        Spacer(minLength: 0)
                        SetupNightHandle(row: row, edge: .unlock, trackWidth: width, draft: $draft)
                    }
                }
                .frame(width: max(end - start, 0))
                .offset(x: start)
                .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// One end of a night. It drags, and it takes the arrow keys (a quarter hour,
/// or an hour with Shift) and VoiceOver's adjustments.
private struct SetupNightHandle: View {
    let row: SetupWeekRow
    let edge: SetupScheduleDraft.Edge
    let trackWidth: CGFloat
    @Binding var draft: SetupScheduleDraft
    @Environment(\.setupMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragStart: Int?
    @FocusState private var isFocused: Bool

    private var minute: Int {
        edge == .lock ? row.night.lock : row.night.unlock
    }

    var body: some View {
        let name = Calendar.current.weekdaySymbols[row.day.rawValue - 1]
        Capsule()
            .fill(isFocused ? SundownPalette.emberDeep : SundownPalette.nightSky.opacity(0.6))
            .frame(
                width: (isFocused ? 5 : 3) * metrics.unit,
                height: (isFocused ? 20 : 14) * metrics.unit
            )
            .padding(.horizontal, (isFocused ? 4 : 5) * metrics.unit)
            .frame(
                width: 24 * metrics.unit,
                height: 28 * metrics.unit,
                alignment: edge == .lock ? .leading : .trailing
            )
            .contentShape(Rectangle())
            .pointerStyle(.frameResize(position: edge == .lock ? .leading : .trailing))
            .gesture(drag)
            .focusable()
            .focused($isFocused)
            // The system's ring would cut through the time beside the handle.
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .downArrow]) { step(-1, press: $0) }
            .onKeyPress(keys: [.rightArrow, .upArrow]) { step(1, press: $0) }
            .accessibilityRepresentation { slider(named: name) }
    }

    /// What VoiceOver meets: a slider that reads and sets this end's time.
    private func slider(named name: String) -> some View {
        let range = draft.axis.range
        return Slider(
            value: Binding(
                get: { Double(minute) },
                set: { draft = draft.moving(edge, of: row.day, to: Int($0)) }
            ),
            in: Double(range.lowerBound) ... Double(range.upperBound), step: 15
        ) {
            Text(
                edge == .lock
                    ? String(
                        localized: "\(name), locks",
                        comment: "VoiceOver name of the time a night locks. The argument is a weekday."
                    )
                    : String(
                        localized: "\(name), unlocks",
                        comment: "VoiceOver name of the time a night unlocks. The argument is a weekday."
                    )
            )
        }
        .accessibilityValue(SetupClock.time(minutes: minute))
    }

    private var drag: some Gesture {
        // Measured in the window: the handle itself moves under the pointer.
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                let start = dragStart ?? minute
                dragStart = start
                let position = draft.axis.position(of: start) + value.translation.width / trackWidth
                draft = draft.moving(edge, of: row.day, to: draft.axis.minute(at: position))
            }
            .onEnded { _ in dragStart = nil }
    }

    private func step(_ direction: Int, press: KeyPress) -> KeyPress.Result {
        move(by: direction * (press.modifiers.contains(.shift) ? 60 : 15))
        return .handled
    }

    private func move(by minutes: Int) {
        withAnimation(CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion)) {
            draft = draft.moving(edge, of: row.day, by: minutes)
        }
    }
}
