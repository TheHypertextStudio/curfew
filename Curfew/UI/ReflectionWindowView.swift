import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Sunrise, or an evening close-out carried past unlock, on the live sky in
/// an ordinary window. The Mac stays usable around it.
struct ReflectionWindowView: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                HorizonSkyView(frame: model.horizonFrame, isDayRunning: false)
                    .ignoresSafeArea()
                ScrollView {
                    content
                        .padding(CurfewSpacing.xLarge)
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .scrollIndicators(.hidden)
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var content: some View {
        switch model.overlayPlan.reflectionWindow {
        case .morning:
            VStack(spacing: 18) {
                Text(model.currentTime, style: .time)
                    .font(.system(
                        size: 64, weight: .semibold,
                        design: model.restAppearance.clockStyle.fontDesign
                    ))
                    .monospacedDigit()
                    .foregroundStyle(SundownPalette.warmWhite)
                    .accessibilityIdentifier("rest-clock")
                SunriseGateView()
            }
        case .evening:
            EveningReflectionCard(usesSolidPanels: reduceTransparency)
                .frame(maxWidth: 560)
                .frame(maxHeight: .infinity)
        case nil:
            EmptyView()
        }
    }
}
