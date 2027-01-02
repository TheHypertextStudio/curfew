import AppKit
import SwiftUI

/// The status item: the drawn sun over a line, lower as curfew nears, on the
/// line in the last half hour and without a sun while locked. While
/// enforcement is degraded the warning badge replaces it and pulses, so a
/// silently broken lock cannot look like business as usual.
struct CurfewMenuBarLabel: View {
    let model: CurfewAppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if model.presentedEnforcementHealth != .active {
                Image(systemName: model.menuBarSymbolName)
                    .symbolEffect(.pulse, isActive: !reduceMotion)
            } else {
                Image(nsImage: HorizonMenuBarGlyph(state: model.menuBarGlyphState).image())
            }
        }
        .accessibilityLabel(model.menuBarAccessibilityLabel)
        .accessibilityIdentifier("curfew-status-item")
        .accessibilityValue(model.menuBarHeaderLine)
    }
}
