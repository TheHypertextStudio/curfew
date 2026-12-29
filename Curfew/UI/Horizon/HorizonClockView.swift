import CurfewKit
import SwiftUI

/// Shared clock view used by Lockout, Sunrise, and compact overlay states so
/// the clock renders at a single base font size and scales smoothly via
/// `.scaleEffect` + `matchedGeometryEffect(id: "rest-clock")` instead of
/// snapping font sizes mid-animation.
struct HorizonClockView: View {
    var date: Date
    var design: Font.Design = .rounded
    var baseFontSize: CGFloat = 120
    var scale: CGFloat = 1.0
    var scaleAnchor: UnitPoint = .center
    var progress: Double = 1.0
    var namespace: Namespace.ID?
    var reduceMotion = false

    var body: some View {
        let segments = LockClockText.parts(date)
        let numerals = LockClockText.numerals(date)
        let periodFont = Font.system(
            size: baseFontSize * 0.28, weight: .semibold, design: design
        )
        let numeralFont = Font.system(
            size: baseFontSize, weight: .semibold, design: design
        )
        let text = segments.enumerated().reduce(Text("")) { partial, item in
            let (index, segment) = item
            let styled = segment.isPeriod
                ? Text(segment.text)
                .font(periodFont)
                .foregroundStyle(SundownPalette.warmWhite.opacity(0.85))
                : Text(segment.text).font(numeralFont)
            return index == 0 ? styled : Text("\(partial) \(styled)")
        }
        let clock = text
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .contentTransition(.numericText())
            .scaleEffect(scale * (0.9 + 0.1 * progress), anchor: scaleAnchor)
            .animation(
                reduceMotion ? nil : CurfewMotion.animation(.microFeedback, reduceMotion: false),
                value: numerals
            )
            .accessibilityLabel(date.formatted(date: .omitted, time: .shortened))
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier("rest-clock")

        if let namespace {
            clock.matchedGeometryEffect(id: "rest-clock", in: namespace)
        } else {
            clock
        }
    }
}
