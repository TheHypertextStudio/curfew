import SwiftUI

/// A quiet line on Today while something stops the Mac from waking for
/// Sunrise. It goes away when the wake is possible again.
struct SunriseWakeNotice: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        if model.isEnforcementRunning, let notice = model.sunriseWakeNotice {
            HStack(spacing: CurfewSpacing.small) {
                Label(notice.sentence, horizonSymbol: .sunrise)
                    .sundownFont(.label, size: 13)
                if notice.fix == .protection {
                    Button {
                        model.settingsDestination = .general
                        model.openSettings()
                    } label: {
                        Text("Open Protection settings")
                            .sundownFont(.label, size: 13)
                            .underline()
                    }
                    .buttonStyle(.plain)
                }
            }
            .foregroundStyle(SundownPalette.supportingText)
            .padding(.bottom, CurfewSpacing.large)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sunrise-wake-notice")
        }
    }
}
