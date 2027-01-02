import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Setup's opening, filling the window: the room at the end of a work day, and
/// the choices on its wall. Choosing goes through the Mac's locked screen.
struct SetupOpeningView<Choices: View>: View {
    let opening: SetupOpening
    let voicePack: VoicePack
    /// When the Mac in the room locks.
    let night: SetupNight
    let animates: Bool
    let skip: () -> Void
    @ViewBuilder var choices: Choices
    @Environment(\.setupMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLeaving: Bool {
        opening == .leaving && animates
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                SetupRoomView(opening: opening, voicePack: voicePack, night: night)
                    .scaleEffect(isLeaving ? 3.5 : 1, anchor: screenAnchor(in: proxy.size))
                    .offset(
                        x: isLeaving ? -155 * metrics.unit : 0,
                        y: isLeaving ? -89 * metrics.unit : 0
                    )
                    .animation(
                        CurfewMotion.animation(.sceneTransition, reduceMotion: !animates),
                        value: isLeaving
                    )
                    .opacity(opening == .leaving ? 0 : 1)
                    .animation(
                        CurfewMotion.animation(.sceneTransition, reduceMotion: !animates)
                            .delay(isLeaving ? 0.35 : 0),
                        value: opening
                    )
                    .accessibilityHidden(true)
                ZStack(alignment: .topLeading) {
                    if opening.showsChoices {
                        choices
                            .environment(\.colorScheme, .dark)
                            .frame(width: 520 * metrics.unit, alignment: .topLeading)
                            .offset(x: 56 * metrics.unit, y: 176 * metrics.unit)
                            .transition(.asymmetric(
                                insertion: .setupArrival(delay: 0, animates: animates),
                                removal: .opacity.animation(
                                    CurfewMotion.animation(
                                        .microFeedback,
                                        reduceMotion: !animates
                                    )
                                )
                            ))
                    }
                }
                .frame(
                    width: SetupRoomShape.design.width * metrics.unit,
                    height: SetupRoomShape.design.height * metrics.unit, alignment: .topLeading
                )
                if opening.isPlaying {
                    Button(GettingStartedCopy.skip, action: skip)
                        .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
                        .keyboardShortcut(.defaultAction)
                        .padding(.trailing, 32 * metrics.unit)
                        .padding(.bottom, 28 * metrics.unit)
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: .infinity,
                            alignment: .bottomTrailing
                        )
                        .transition(.opacity)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .clipped()
        .allowsHitTesting(opening != .leaving)
    }

    /// The middle of the Mac's screen, as a share of the window.
    private func screenAnchor(in size: CGSize) -> UnitPoint {
        guard size.width > 0, size.height > 0 else { return .center }
        let design = SetupRoomShape.design
        let screen = SetupRoomScene.screen
        return UnitPoint(
            x: 0.5 + (screen.midX - design.width / 2) * metrics.unit / size.width,
            y: 0.5 + (screen.midY - design.height / 2) * metrics.unit / size.height
        )
    }
}

/// The room itself, drawn from ``SetupRoomScene`` at the opening's moment.
private struct SetupRoomView: View {
    let opening: SetupOpening
    let voicePack: VoicePack
    let night: SetupNight
    @Environment(\.setupMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(
            minimumInterval: 1.0 / 60.0,
            paused: !opening.isMoving
        )) { context in
            let time = opening.elapsed(at: context.date)
            ZStack {
                canvas(SetupRoomScene.room(at: time))
                screen(at: time, moonDate: context.date)
                canvas(SetupRoomScene.document(at: time))
            }
        }
    }

    private func canvas(_ layers: [SetupRoomLayer]) -> some View {
        let unit = metrics.unit
        return Canvas { context, size in
            let design = SetupRoomShape.design
            context.translateBy(
                x: (size.width - design.width * unit) / 2,
                y: (size.height - design.height * unit) / 2
            )
            context.scaleBy(x: unit, y: unit)
            for layer in layers {
                var layerContext = context
                for clip in layer.clips {
                    layerContext.clip(to: Path(outlines: clip))
                }
                layerContext.opacity = layer.opacity
                layerContext.fill(
                    Path(outlines: layer.outlines),
                    with: .color(SundownPalette.sky(layer.color))
                )
            }
        }
    }

    /// The Mac's screen: the wallpaper, and the time once it is locked.
    private func screen(at time: Double, moonDate: Date) -> some View {
        let unit = metrics.unit
        let area = SetupRoomScene.screen
        let design = SetupRoomShape.design
        return ZStack {
            HorizonSkyView(
                frame: SetupSky.frame(
                    at: SetupOpening.skyMinute(at: time), moon: 0, moonDate: moonDate
                ),
                isDayRunning: false
            )
            .frame(height: SetupSky.skyHeight(
                area.height * unit, horizonAt: SetupSky.lockedHorizon
            ))
            // Taller than the screen, but the words are centered on the screen.
            .frame(height: area.height * unit, alignment: .top)
            SetupLockedScreen(
                curfew: SetupClock.date(minutes: night.lock),
                headline: voicePack.lockedHeadline, numeral: 50 * unit
            )
            .opacity(opening == .leaving ? 0 : SetupOpening.lockOpacity(at: time))
            .animation(
                CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion)
                    .delay(reduceMotion ? 0 : 0.35),
                value: opening == .leaving
            )
        }
        .environment(\.horizonPalette, .standard)
        .frame(width: area.width * unit, height: area.height * unit)
        .clipShape(.rect(cornerRadius: SetupRoomScene.screenCornerRadius * unit))
        .offset(
            x: (area.midX - design.width / 2) * unit, y: (area.midY - design.height / 2) * unit
        )
    }
}

/// The lock's clock and headline, as the real lock shows them, at a small size.
/// The unlock time isn't here because the lock hides it until the person asks.
struct SetupLockedScreen: View {
    let curfew: Date
    let headline: String
    let numeral: CGFloat

    var body: some View {
        VStack(spacing: numeral * 0.24) {
            HorizonClockView(date: curfew, baseFontSize: numeral, reduceMotion: true)
            Text(headline)
                .font(SundownType.headline(numeral * 0.27))
                .lineLimit(1)
        }
        .foregroundStyle(SundownPalette.warmWhite)
    }
}

/// Clock times for setup's pictures, in the person's own format.
enum SetupClock {
    static func date(minutes: Int) -> Date {
        let midnight = Calendar.current.startOfDay(for: Date())
        return Calendar.current.date(
            bySettingHour: minutes / 60 % 24, minute: minutes % 60, second: 0, of: midnight
        ) ?? midnight
    }

    static func time(minutes: Int) -> String {
        date(minutes: minutes).formatted(date: .omitted, time: .shortened)
    }

    static func hour(minutes: Int) -> String {
        date(minutes: minutes).formatted(.dateTime.hour())
    }

    /// The time without AM or PM, as a clock face shows it.
    static func digits(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
    }
}

private extension Path {
    init(outlines: [[CGPoint]]) {
        self.init { path in
            for outline in outlines {
                path.addLines(outline)
                path.closeSubpath()
            }
        }
    }
}
