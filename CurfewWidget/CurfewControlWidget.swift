import AppIntents
import CurfewKit
import SwiftUI
import WidgetKit

/// Control Center widget (macOS 15+) that surfaces Curfew's current phase and
/// minutes-until-curfew, and opens the app when tapped.
///
/// It reads the same shared snapshot the timeline widget reads
/// (`WidgetSharedStateStore` → settings → `CurfewEnforcementEngine`), so the
/// control, the timeline widget, and the app never disagree about state.
struct CurfewControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(
            kind: CurfewControlIdentity.kind,
            provider: CurfewControlValueProvider()
        ) { value in
            ControlWidgetButton(action: OpenCurfewControlIntent()) {
                Label(value.label, systemImage: value.symbolName)
            }
        }
        .displayName("Curfew")
        .description("Time left until curfew. Opens Curfew.")
    }
}

/// Stable Control Center widget `kind`, shared with the app so it can reload
/// the control.
enum CurfewControlIdentity {
    static let kind = CurfewWidgetIdentity.controlKind
}

/// Supplies the control's display value, recomputed each time Control Center
/// refreshes. Reuses the timeline provider's read path so the control matches
/// the rest of the surface.
struct CurfewControlValueProvider: ControlValueProvider {
    /// What the control renders: a short label and an SF Symbol keyed to phase.
    struct Value {
        var label: String
        var symbolName: String
    }

    /// Gallery preview value (no live read).
    var previewValue: Value {
        Value(label: "Curfew", symbolName: "sun.horizon")
    }

    /// Live value pulled from the shared snapshot at refresh time, through
    /// the same forecast the timeline widget draws from, so the control shows
    /// the same countdown, extensions and overrides included.
    func currentValue() async throws -> Value {
        let now = Date()
        let moment = CurfewWidgetProvider.forecast(at: now).moment(at: now)
        return value(for: moment.phase, minutesRemaining: moment.minutesRemaining)
    }

    private func value(for phase: String, minutesRemaining: Int) -> Value {
        switch phase {
        case "locked":
            Value(label: "Locked", symbolName: "lock.fill")
        case "released":
            Value(label: "Unlocked", symbolName: "lock.open")
        case "day_off":
            Value(label: "Day off", symbolName: "sun.max")
        default:
            Value(
                label: CurfewWidgetPresentation.countdown(minutes: minutesRemaining),
                symbolName: "sun.horizon"
            )
        }
    }
}

/// Opens Curfew when the control is tapped. Lives in the widget extension so
/// the control can reference it; `openAppWhenRun` brings the host app forward.
struct OpenCurfewControlIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Curfew"

    /// Tapping the control should foreground the app.
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        .result()
    }
}
