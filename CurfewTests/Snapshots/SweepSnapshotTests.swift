import CurfewKit
#if DEBUG
    import AppKit
    @testable import Curfew
    import SwiftUI
    import XCTest

    /// Settings, Schedule, the questions editor and the widget in both
    /// appearances, for reviewing the copy and Settings sweep by eye.
    extension DestinationSnapshotTests {
        func testRenderSettingsPanesInBothAppearances() throws {
            let directory = try Self.snapshotsDirectory()
            let model = Self.demoModel()
            for section in SettingsSection.allCases {
                for (appearance, suffix) in [
                    (NSAppearance.Name.aqua, "light"),
                    (.darkAqua, "dark")
                ] {
                    try renderHosted(
                        SettingsView(initialSection: section).environment(model),
                        named: "sweep-settings-\(section.id)-\(suffix)",
                        width: 900, height: 680, appearance: appearance, to: directory
                    )
                }
            }
        }

        func testRenderScheduleAndQuestionsEditor() throws {
            let directory = try Self.snapshotsDirectory()
            let model = Self.demoModel()
            for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
                try renderHosted(
                    ScheduleView().environment(model),
                    named: "sweep-schedule-\(suffix)",
                    width: 960, height: 1180, appearance: appearance, to: directory
                )
                try renderHosted(
                    ReflectionPromptsView().environment(model)
                        .background(CurfewTheme.canvas),
                    named: "sweep-questions-\(suffix)",
                    width: 960, height: 1500, appearance: appearance, to: directory
                )
            }
        }

        func testRenderWidgetSizes() throws {
            let directory = try Self.snapshotsDirectory()
            let now = Date()
            for (name, presentation) in Self.widgetStates(now: now) {
                for (appearance, suffix) in [
                    (NSAppearance.Name.aqua, "light"),
                    (.darkAqua, "dark")
                ] {
                    try renderHosted(
                        widgetTile(CurfewWidgetFace(
                            presentation: presentation, size: .small, includesBackground: true
                        )),
                        named: "sweep-widget-small-\(name)-\(suffix)",
                        width: 202, height: 202, appearance: appearance, to: directory
                    )
                    try renderHosted(
                        widgetTile(CurfewWidgetFace(
                            presentation: presentation, size: .medium, includesBackground: true
                        )),
                        named: "sweep-widget-medium-\(name)-\(suffix)",
                        width: 396, height: 202, appearance: appearance, to: directory
                    )
                }
            }
            try renderHosted(
                Self.widgetPlayfulMatrix(now: now),
                named: "widget-playful-matrix",
                width: 1280, height: 1030, appearance: .darkAqua, to: directory
            )
        }

        private static func widgetStates(now: Date) -> [(String, CurfewWidgetPresentation)] {
            [
                ("afternoon", .init(
                    phase: "working", minutesRemaining: 437,
                    lockDate: now.addingTimeInterval(437 * 60), unlockDate: nil,
                    dayMinutes: 17 * 60
                )),
                ("working", .init(
                    phase: "working", minutesRemaining: 150,
                    lockDate: now.addingTimeInterval(150 * 60), unlockDate: nil,
                    dayMinutes: 17 * 60
                )),
                ("final-minute", .init(
                    phase: "warning", minutesRemaining: 1,
                    lockDate: now.addingTimeInterval(60), unlockDate: nil,
                    dayMinutes: 17 * 60
                )),
                ("warning", .init(
                    phase: "warning", minutesRemaining: 12,
                    lockDate: now.addingTimeInterval(12 * 60), unlockDate: nil
                )),
                ("paused", .init(
                    phase: "working", minutesRemaining: 135,
                    lockDate: now.addingTimeInterval(135 * 60), unlockDate: nil,
                    isCountdownPaused: true
                )),
                ("released", .init(
                    phase: "released", minutesRemaining: 0,
                    lockDate: nil, unlockDate: now.addingTimeInterval(9 * 3600)
                )),
                ("locked", .init(
                    phase: "locked", minutesRemaining: 0,
                    lockDate: nil, unlockDate: now.addingTimeInterval(9 * 3600)
                )),
                ("day-off", .init(
                    phase: "day_off", minutesRemaining: 0, lockDate: nil, unlockDate: nil
                ))
            ]
        }

        /// The small widget through one day, every face taken from the single
        /// timeline WidgetKit would get at 7 AM, so the frames show what the
        /// desktop shows later that day without a reload.
        func testRenderWidgetTimelineThroughTheDay() throws {
            let directory = try Self.snapshotsDirectory()
            let calendar = Calendar.current
            func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
                calendar.date(from: DateComponents(
                    year: 2026, month: 12, day: 11, hour: hour, minute: minute, second: second
                )) ?? .distantPast
            }
            let night = DayRule(isDayOff: false, lockMinutes: 22 * 60, unlockMinutes: 5 * 60)
            let nightly = WeeklySchedule(
                rules: Dictionary(uniqueKeysWithValues: Weekday.allCases.map { ($0, night) })
            )
            let timeline = CurfewWidgetTimeline(
                now: at(7, 0), schedule: nightly, live: nil, calendar: calendar
            )
            let frames = [
                ("0700", at(7, 0)), ("1443", at(14, 43)), ("2145", at(21, 45)),
                ("2159", at(21, 59, 30)), ("2200", at(22, 0))
            ]
            for (name, date) in frames {
                let moment = try XCTUnwrap(timeline.moment(at: date))
                let presentation = CurfewWidgetPresentation(
                    phase: moment.phase, minutesRemaining: moment.minutesRemaining,
                    lockDate: moment.lockDate, unlockDate: moment.unlockDate,
                    dayMinutes: moment.dayMinutes
                )
                for (appearance, suffix) in [
                    (NSAppearance.Name.aqua, "light"),
                    (.darkAqua, "dark")
                ] {
                    try renderHosted(
                        widgetTile(CurfewWidgetFace(
                            presentation: presentation, size: .small, includesBackground: true
                        )),
                        named: "sweep-widget-day-\(name)-\(suffix)",
                        width: 202, height: 202, appearance: appearance, to: directory
                    )
                }
            }
        }

        /// Full-bleed desktop widget container preview without extra inner padding.
        private func widgetTile(_ face: some View) -> some View {
            face
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.24), radius: 10, y: 4)
                .padding(16)
                .background(Color(nsColor: .underPageBackgroundColor))
        }

        private static func widgetCard(
            _ presentation: CurfewWidgetPresentation,
            size: CurfewWidgetFaceSize,
            isFullColor: Bool = true,
            tintedLight: Bool = false
        ) -> some View {
            let width: CGFloat = size == .small ? 158 : 332
            let fill: Color = isFullColor
                ? .clear
                : (tintedLight ? Color.white.opacity(0.72) : Color.white.opacity(0.14))
            let stroke: Color = isFullColor
                ? Color.white.opacity(0.10)
                : (tintedLight ? Color.black.opacity(0.08) : Color.white.opacity(0.20))
            return CurfewWidgetFace(
                presentation: presentation,
                size: size,
                isFullColor: isFullColor,
                includesBackground: true
            ) {
                CurfewMoreTimePillLabel(isFullColor: isFullColor)
            }
            .frame(width: width, height: 158)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(stroke, lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(tintedLight ? 0.10 : 0.28), radius: 8, y: 3)
        }

        private static func widgetMatrixPhases(
            now: Date,
            clock: @escaping (Date) -> String
        ) -> [(String, CurfewWidgetPresentation)] {
            [
                ("Morning", .init(
                    phase: "working", minutesRemaining: 450,
                    lockDate: now.addingTimeInterval(450 * 60), unlockDate: nil,
                    dayMinutes: 540, timeFormatter: clock
                )),
                ("Last hour", .init(
                    phase: "working", minutesRemaining: 55,
                    lockDate: now.addingTimeInterval(55 * 60), unlockDate: nil,
                    dayMinutes: 540, timeFormatter: clock
                )),
                ("Warning", .init(
                    phase: "warning", minutesRemaining: 12,
                    lockDate: now.addingTimeInterval(12 * 60), unlockDate: nil,
                    dayMinutes: 540, timeFormatter: clock
                )),
                ("Paused", .init(
                    phase: "working", minutesRemaining: 135,
                    lockDate: now.addingTimeInterval(135 * 60), unlockDate: nil,
                    isCountdownPaused: true, timeFormatter: clock
                )),
                ("Released", .init(
                    phase: "released", minutesRemaining: 0,
                    lockDate: nil, unlockDate: now.addingTimeInterval(8 * 3600),
                    timeFormatter: clock
                )),
                ("Locked", .init(
                    phase: "locked", minutesRemaining: 0,
                    lockDate: nil, unlockDate: now.addingTimeInterval(9 * 3600),
                    timeFormatter: clock
                )),
                ("Day off", .init(
                    phase: "day_off", minutesRemaining: 0,
                    lockDate: nil, unlockDate: nil,
                    timeFormatter: clock
                ))
            ]
        }

        private static func widgetPlayfulMatrix(now: Date) -> some View {
            let clock: (Date) -> String = { $0.formatted(date: .omitted, time: .shortened) }
            let phases = widgetMatrixPhases(now: now, clock: clock)
            return VStack(alignment: .leading, spacing: 20) {
                Text("Curfew Desktop Widgets — Sundown, Desert, Polar & Tinted Mode")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                matrixSectionLabel("Small — All phases (Sundown)")
                HStack(spacing: 14) {
                    ForEach(Array(phases.enumerated()), id: \.offset) { _, item in
                        VStack(spacing: 6) {
                            widgetCard(item.1, size: .small)
                            caption(item.0)
                        }
                    }
                }
                matrixMediumRow(
                    title: "Medium — Working, Warning, Paused",
                    indices: [0, 2, 3],
                    phases: phases
                )
                matrixMediumRow(
                    title: "Medium — Released, Locked, Day off",
                    indices: [4, 5, 6],
                    phases: phases
                )
                HStack(alignment: .top, spacing: 28) {
                    paletteRow(now: now, clock: clock)
                    tintedRow(now: now, clock: clock)
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(red: 0.09, green: 0.10, blue: 0.13))
        }

        private static func matrixMediumRow(
            title: String,
            indices: [Int],
            phases: [(String, CurfewWidgetPresentation)]
        ) -> some View {
            VStack(alignment: .leading, spacing: 8) {
                matrixSectionLabel(title)
                HStack(spacing: 16) {
                    ForEach(indices, id: \.self) { index in
                        VStack(spacing: 6) {
                            widgetCard(phases[index].1, size: .medium)
                            caption(phases[index].0)
                        }
                    }
                }
            }
        }

        private static func paletteRow(now: Date, clock: @escaping (Date) -> String) -> some View {
            VStack(alignment: .leading, spacing: 8) {
                matrixSectionLabel("Palettes — Desert & Polar (Working / Warning / Locked)")
                HStack(spacing: 12) {
                    ForEach([
                        (
                            "Desert work",
                            RestAppearancePreferences.Palette.warmAmber,
                            "working",
                            380
                        ),
                        ("Desert dusk", .warmAmber, "warning", 14),
                        ("Polar work", .coolTwilight, "working", 380),
                        ("Polar night", .coolTwilight, "locked", 0)
                    ], id: \.0) { label, palette, phase, minutes in
                        VStack(spacing: 6) {
                            widgetCard(
                                CurfewWidgetPresentation(
                                    phase: phase,
                                    minutesRemaining: minutes,
                                    lockDate: phase == "locked" ? nil : now
                                        .addingTimeInterval(TimeInterval(minutes * 60)),
                                    unlockDate: phase == "locked" ? now
                                        .addingTimeInterval(9 * 3600) : nil,
                                    dayMinutes: 540,
                                    palette: palette,
                                    timeFormatter: clock
                                ),
                                size: .small
                            )
                            caption(label)
                        }
                    }
                }
            }
        }

        private static func tintedRow(now: Date, clock: @escaping (Date) -> String) -> some View {
            let working = CurfewWidgetPresentation(
                phase: "working", minutesRemaining: 150,
                lockDate: now.addingTimeInterval(150 * 60), unlockDate: nil,
                dayMinutes: 540, timeFormatter: clock
            )
            let locked = CurfewWidgetPresentation(
                phase: "locked", minutesRemaining: 0,
                lockDate: nil, unlockDate: now.addingTimeInterval(9 * 3600),
                timeFormatter: clock
            )
            return VStack(alignment: .leading, spacing: 8) {
                matrixSectionLabel("Tinted / Monochrome Mode")
                HStack(spacing: 12) {
                    VStack(spacing: 6) {
                        widgetCard(working, size: .small, isFullColor: false, tintedLight: true)
                            .environment(\.colorScheme, .light)
                            .padding(8)
                            .background(Color(white: 0.90), in: RoundedRectangle(cornerRadius: 26))
                        caption("Light desktop")
                    }
                    VStack(spacing: 6) {
                        widgetCard(locked, size: .small, isFullColor: false, tintedLight: false)
                            .environment(\.colorScheme, .dark)
                            .padding(8)
                            .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 26))
                        caption("Dark desktop")
                    }
                }
            }
        }

        private static func matrixSectionLabel(_ text: String) -> some View {
            Text(text)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.68))
        }

        private static func caption(_ text: String) -> some View {
            Text(text)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.75))
        }
    }
#endif
