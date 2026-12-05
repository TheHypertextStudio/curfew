import SwiftUI

/// A quiet line on Today while something stops the Mac from waking for
/// Sunrise. It goes away when the wake is possible again.
struct SunriseWakeNotice: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        if let notice = model.sunriseWakeNotice {
            HStack(spacing: CurfewSpacing.small) {
                Label(notice.sentence, horizonSymbol: .sunrise)
                    .sundownFont(.label, size: 13)
                if notice.fix == .protection {
                    Button("Open Protection settings") {
                        model.settingsDestination = .general
                        model.openSettings()
                    }
                    .buttonStyle(.link)
                }
            }
            .foregroundStyle(SundownPalette.supportingText)
            .padding(.bottom, CurfewSpacing.large)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sunrise-wake-notice")
        }
    }
}
