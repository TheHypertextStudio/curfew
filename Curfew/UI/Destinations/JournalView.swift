import AppKit
import CurfewKit
import SwiftUI
import UniformTypeIdentifiers

/// "Journal" workspace destination — the reflective archive: the week's sundown
/// chart (``JournalSundownView``), the neutral rating trends and per-entry
/// reflections (``JournalReflectionsView``), and an export menu (Markdown /
/// JSON / Share) for getting a week's journal out of the app.
struct JournalView: View {
    @Environment(CurfewAppModel.self) private var model

    /// Which face of Reflect is showing: the read-only archive, or the prompt
    /// editor that shapes it.
    @State private var mode: ReflectMode = .entries

    /// The two faces of the Reflect destination.
    private enum ReflectMode: String, CaseIterable, Identifiable {
        /// The week's chart + reflection entries (read-only archive).
        case entries
        /// The morning / evening prompt editor.
        case prompts

        var id: String {
            rawValue
        }

        var title: String {
            switch self {
            case .entries: "Entries"
            case .prompts: "Prompts"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            modeBar
            switch mode {
            case .entries:
                entriesContent
            case .prompts:
                ReflectionPromptsView()
                    .environment(model)
            }
        }
        // One opaque adaptive canvas behind the whole destination — it extends
        // under the title bar and all the way to the window edge (under the
        // scroller), so the desktop/sky can't peek through the scrollbar. Journal
        // is a utility surface; no living sky stretched behind the content.
        .background(CurfewTheme.canvas.ignoresSafeArea())
    }

    /// Mode switcher pinned at the top of the destination: the Entries|Prompts
    /// segmented control leading, and (in Entries) the export menu trailing.
    private var modeBar: some View {
        HStack(spacing: CurfewSpacing.medium) {
            Picker("View", selection: $mode) {
                ForEach(ReflectMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Spacer(minLength: 0)

            if mode == .entries {
                exportMenu
            }
        }
        .padding(.horizontal, CurfewSpacing.xLarge)
        .padding(.vertical, CurfewSpacing.medium)
        .background(CurfewTheme.canvas)
    }

    /// The read-only archive: the week's sundown chart and per-entry reflections.
    private var entriesContent: some View {
        let dayDate = model.currentDayDate
        let rollup = model.thisWeekRollup(for: dayDate)
        let reflections = model.reflections(inWeekOf: dayDate)
        return ScrollView {
            VStack(spacing: 0) {
                JournalSundownView(
                    dateRange: Self.dateRange(for: rollup),
                    nights: Self.nights(
                        for: rollup,
                        schedule: model.editableSchedule,
                        now: dayDate
                    ),
                    footnote: Self.footnote(for: rollup)
                )

                JournalReflectionsView(
                    reflections: reflections,
                    referenceDate: dayDate,
                    onConfigurePrompts: { mode = .prompts }
                )
            }
        }
        .scrollIndicators(.hidden)
    }

    /// Export affordance floated over the Journal header: save a Markdown or
    /// JSON file, or share/copy this week's journal. Mirrors the NSSavePanel
    /// pattern in ``ThisWeekView``.
    private var exportMenu: some View {
        let dayDate = model.currentDayDate
        return Menu {
            Button("Export as Markdown…") { exportReflections(asJSON: false) }
            Button("Export as JSON…") { exportReflections(asJSON: true) }
            Divider()
            Button("Copy this week") {
                let markdown = model.exportReflectionsMarkdown(inWeekOf: model.currentTime)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(markdown, forType: .string)
            }
            ShareLink(
                "Share this week",
                item: WeeklyReflectionsShareDocument(
                    reflections: model.reflections(inWeekOf: dayDate)
                ),
                preview: SharePreview("This week's reflections")
            )
        } label: {
            Image(systemName: "square.and.arrow.up")
                .imageScale(.large)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Export or share this week's reflections")
        .accessibilityLabel("Export reflections")
    }

    /// Opens an NSSavePanel and writes this week's reflections as Markdown or
    /// JSON. Defaults the filename per format; failures surface non-modally.
    private func exportReflections(asJSON: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = asJSON
            ? [.json]
            : [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = asJSON
            ? "curfew-reflections.json"
            : "curfew-reflections.md"
        let now = model.currentTime
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let text = asJSON
                ? model.exportReflectionsJSON(inWeekOf: now)
                : model.exportReflectionsMarkdown(inWeekOf: now)
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                NSApp.presentError(error)
            }
        }
    }

    private static func nights(
        for rollup: WeeklyActivityRollup,
        schedule: WeeklySchedule,
        now: Date
    ) -> [(day: String, state: JournalSundownView.NightState)] {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        return rollup.days.map { daily in
            (
                day: narrowDayFormatter.string(from: daily.day),
                state: state(
                    for: daily,
                    schedule: schedule,
                    todayStart: todayStart,
                    calendar: calendar
                )
            )
        }
    }

    private static func state(
        for daily: DailyActivityRollup,
        schedule: WeeklySchedule,
        todayStart: Date,
        calendar: Calendar
    ) -> JournalSundownView.NightState {
        if calendar.startOfDay(for: daily.day) >= todayStart {
            return .upcoming
        }
        if schedule.rule(for: daily.day).isDayOff {
            return .off
        }
        if daily.overrideCount > 0 {
            return .overridden
        }
        if daily.hadLockout {
            return .kept
        }
        return .off
    }

    private static func footnote(for rollup: WeeklyActivityRollup) -> String {
        let extensions = rollup.totalExtensionCount
        let overrides = rollup.totalOverrideCount
        let extLabel = "\(extensions) extension\(extensions == 1 ? "" : "s")"
        let ovrLabel = "\(overrides) override\(overrides == 1 ? "" : "s")"
        return "\(extLabel), \(ovrLabel) this week"
    }

    private static func dateRange(for rollup: WeeklyActivityRollup) -> String {
        guard let first = rollup.days.first?.day, let last = rollup.days.last?.day else {
            return "This week"
        }
        return "\(monthDayFormatter.string(from: first))–\(dayFormatter.string(from: last))"
    }

    private static let narrowDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEEE"
        return formatter
    }()

    private static let monthDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d"
        return formatter
    }()
}

/// Defers Markdown serialisation for `ShareLink` until the user triggers a share
/// action instead of rebuilding the export string on every view evaluation.
private struct WeeklyReflectionsShareDocument: Transferable, Sendable {
    let reflections: [Reflection]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { document in
            Data(ReflectionExport.markdown(document.reflections).utf8)
        }
    }
}
