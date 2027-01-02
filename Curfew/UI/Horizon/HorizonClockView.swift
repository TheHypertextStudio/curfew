import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Shared clock view used by Lockout, Sunrise, and compact overlay states.
/// Renders at one base font size, scales smoothly via `.scaleEffect` and
/// `matchedGeometryEffect(id: "rest-clock")`, and uses CoreText optical
/// metrics so numerals and AM/PM sit tightly aligned inside a cap-height slot.
struct HorizonClockView: View {
    var date: Date
    var design: Font.Design = .rounded
    var baseFontSize: CGFloat = 120
    var scale: CGFloat = 1.0
    var scaleAnchor: UnitPoint = .center
    var progress: Double = 1.0
    var namespace: Namespace.ID?
    var reduceMotion = false

    private var clockStyle: RestAppearancePreferences.ClockStyle {
        switch design {
        case .serif: .serif
        case .default: .standard
        default: .rounded
        }
    }

    var body: some View {
        let segments = LockClockText.parts(date)
        let numerals = LockClockText.numerals(date)
        let metrics = HorizonOpticalMetrics.glyphMetrics(fontSize: baseFontSize, style: clockStyle)
        let periodFont = Font.system(
            size: baseFontSize * 0.28, weight: .semibold, design: design
        )
        let numeralFont = Font.system(
            size: baseFontSize, weight: .semibold, design: design
        )
        let clock = HStack(
            alignment: .firstTextBaseline,
            spacing: max(4, baseFontSize * 0.055)
        ) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                if segment.isPeriod {
                    Text(segment.text)
                        .font(periodFont)
                        .foregroundStyle(SundownPalette.warmWhite.opacity(0.85))
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    Text(segment.text)
                        .font(numeralFont)
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .layoutPriority(1)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                }
            }
        }
        .lineLimit(1)
        .padding(.top, -metrics.topDeadSpace)
        .padding(
            .bottom,
            -HorizonOpticalMetrics.clockBottomDeadSpace(
                sample: numerals, fontSize: baseFontSize, style: clockStyle
            )
        )
        .scaleEffect(scale * (0.9 + 0.1 * progress), anchor: scaleAnchor)
        .animation(
            reduceMotion ? nil : CurfewMotion.animation(.microFeedback, reduceMotion: false),
            value: numerals
        )
        // The numerals and AM/PM are separate texts; VoiceOver reads one time.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date.formatted(date: .omitted, time: .shortened))
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("rest-clock")

        if let namespace, !reduceMotion {
            clock.matchedGeometryEffect(id: "rest-clock", in: namespace)
        } else {
            clock
        }
    }
}
