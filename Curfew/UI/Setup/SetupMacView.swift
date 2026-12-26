import AppKit
import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// The small Mac that stands on setup's horizon and shows what a choice does.
/// It is a picture: it takes no focus and no input.
struct SetupMacView: View {
    let scene: SetupMacScene
    let voicePack: VoicePack
    /// The next curfew and unlock, for the locked screen and the menu bar.
    let curfew: Date
    let unlock: Date
    let animates: Bool
    @Environment(\.setupMetrics) private var metrics

    private static let screen = CGSize(width: 336, height: 212)
    private static let menuBarHeight: CGFloat = 14
    private static let metal = HorizonRGB(0.34, 0.36, 0.53)
    private static let bezel = HorizonRGB(0.032, 0.032, 0.075)

    var body: some View {
        VStack(spacing: 0) {
            display
                .frame(width: Self.screen.width, height: Self.screen.height)
                .environment(\.colorScheme, .light)
                .clipShape(.rect(cornerRadius: 6))
                .padding(.horizontal, 6)
                .padding(.vertical, 7)
                .background(SundownPalette.sky(Self.bezel), in: .rect(cornerRadius: 12))
            UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6)
                .fill(SundownPalette.sky(Self.metal))
                .frame(width: 376, height: 10)
        }
        .scaleEffect(metrics.unit * (scene.isNear ? 1.24 : 1), anchor: .bottom)
        .offset(y: scene.isUp ? 0 : 340 * metrics.unit)
        .animation(animates ? .spring(duration: 0.9, bounce: 0.08) : nil, value: scene.isUp)
        .animation(animates ? .spring(duration: 0.7, bounce: 0.05) : nil, value: scene.isNear)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var display: some View {
        ZStack(alignment: .topLeading) {
            HorizonSkyView(
                frame: SetupSky.frame(
                    at: scene.skyMinute, moon: scene.showsMoon ? 1 : 0, moonDate: curfew
                ),
                isDayRunning: false
            )
            .environment(\.horizonPalette, .standard)
            .frame(height: SetupSky.skyHeight(Self.screen.height, horizonAt: scene.horizon))
            // Taller than the screen, but the words are centered on the screen.
            .frame(height: Self.screen.height, alignment: .top)
            .id([scene.skyMinute, scene.horizon])
            .transition(.opacity)
            content
                .transition(.opacity)
        }
        .animation(.easeInOut(duration: animates ? 0.45 : 0.2), value: scene)
    }

    @ViewBuilder private var content: some View {
        switch scene.screen {
        case .working, .focused, .settings, .warning:
            desktop
        case .asking(let gate, let prompts):
            SetupMacQuestions(gate: gate, prompts: prompts).id(prompts.map(\.id))
        case .locked:
            SetupLockedScreen(
                curfew: curfew, headline: voicePack.lockedHeadline, numeral: 46
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: The desktop

    private var isFocused: Bool {
        scene.screen == .focused
    }

    private var minutesLeft: Int {
        scene.minutesLeft(
            dayMinutes: SetupMacScene.dayMinutes(curfew: curfew, unlock: unlock)
        )
    }

    private var desktop: some View {
        ZStack(alignment: .topLeading) {
            // System Settings takes their place, so no slivers show around it.
            workWindows.opacity(scene.screen == .settings ? 0 : 1)
            if scene.screen == .settings {
                SetupMacSettings(animates: animates)
                    .frame(width: 220, height: 164)
                    .offset(x: 58, y: 28)
            }
            menuBar
            if case .warning(let stage, let minutes) = scene.screen {
                SetupMacWarning(minutes: minutes, line: voicePack.stageLine(stage))
                    .frame(width: 142)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 8)
                    .padding(.top, 20)
                    .id(minutes)
                    .transition(
                        animates ? .move(edge: .trailing).combined(with: .opacity) : .opacity
                    )
            }
        }
        .frame(width: Self.screen.width, height: Self.screen.height, alignment: .topLeading)
    }

    private var workWindows: some View {
        ZStack(alignment: .topLeading) {
            SetupMacWindow(lines: 7)
                .frame(width: 150, height: 112)
                .offset(x: isFocused ? -170 : 26, y: 34)
            SetupMacWindow(lines: 5, isDark: true)
                .frame(width: 118, height: 78)
                .offset(x: 58, y: isFocused ? 230 : 116)
            SetupMacWindow(lines: isFocused ? 9 : 6)
                .frame(width: isFocused ? 248 : 160, height: isFocused ? 164 : 118)
                .offset(x: isFocused ? 44 : 142, y: isFocused ? 30 : 62)
        }
    }

    private var menuBar: some View {
        HStack(spacing: 8) {
            Text("Pages").fontWeight(.bold)
            Text("File")
            Text("Edit")
            Spacer(minLength: 0)
            if scene.showsMenuBarItem {
                HStack(spacing: 3) {
                    Image(systemName: "moon.fill")
                    Text(Duration.seconds(minutesLeft * 60).formatted(
                        .units(allowed: [.hours, .minutes], width: .narrow)
                    ))
                    .monospacedDigit()
                }
                .transition(.opacity)
            }
            Text(clock.formatted(date: .omitted, time: .shortened)).monospacedDigit()
        }
        .font(SundownType.body(7.5))
        .foregroundStyle(GettingStartedPalette.ink)
        .padding(.horizontal, 8)
        .frame(height: Self.menuBarHeight)
        .background(alignment: .top) {
            // As tall as the screen, so the screen's round corners don't also
            // round the bottom of the bar.
            let end = Self.menuBarHeight / Self.screen.height
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.35), location: end),
                    .init(color: .clear, location: end)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: Self.screen.height)
        }
    }

    private var clock: Date {
        curfew.addingTimeInterval(-Double(minutesLeft) * 60)
    }
}

/// A window with lines of writing in it.
private struct SetupMacWindow: View {
    let lines: Int
    var isDark = false

    private static let widths: [CGFloat] = [0.92, 0.84, 0.95, 0.7, 0.88, 0.62, 0.9, 0.8, 0.55]

    var body: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: 5) {
                Capsule().frame(width: proxy.size.width * 0.36, height: 5)
                ForEach(0 ..< lines, id: \.self) { line in
                    Capsule()
                        .frame(
                            width: (proxy.size.width - 24) * Self.widths[line % Self.widths.count],
                            height: 3
                        )
                        .opacity(0.35)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 18)
        }
        .foregroundStyle(isDark ? GettingStartedPalette.ink : SundownPalette.nightPanel)
        .background(isDark ? SundownPalette.nightPanel : GettingStartedPalette.ink)
        .clipShape(.rect(cornerRadius: 6))
        // Two light windows need an edge where one lies on the other.
        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
    }
}

/// System Settings, open on Accessibility, with Curfew arriving in its list
/// the way a person drags it there.
private struct SetupMacSettings: View {
    let animates: Bool

    private static let period = 3.6

    var body: some View {
        TimelineView(.animation(paused: !animates)) { context in
            let time = animates
                ? context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: Self.period) : Self.period
            let travel = SetupOpening.smoothstep(0.3, 1.8, time)
            let isListed = travel >= 1
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Accessibility").font(SundownType.title(10))
                    row(widthOfName: 46)
                    row(widthOfName: 62)
                    HStack(spacing: 6) {
                        Image(nsImage: NSApplication.shared.applicationIconImage)
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text("Curfew").font(SundownType.strong(9))
                        Spacer(minLength: 0)
                        toggle
                    }
                    .opacity(isListed ? 1 : 0)
                }
                .padding(14)
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 30, height: 30)
                    .offset(x: 200 - 188 * travel, y: 142 - 38 * travel)
                    .opacity(isListed ? 0 : 1)
            }
        }
        .foregroundStyle(SundownPalette.nightPanel)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GettingStartedPalette.ink, in: .rect(cornerRadius: 8))
    }

    private func row(widthOfName: CGFloat) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4).frame(width: 18, height: 18).opacity(0.25)
            Capsule().frame(width: widthOfName, height: 4).opacity(0.35)
            Spacer(minLength: 0)
            toggle
        }
    }

    private var toggle: some View {
        Capsule()
            .fill(SundownPalette.emberDeep)
            .frame(width: 20, height: 12)
            .overlay(alignment: .trailing) {
                Circle().fill(GettingStartedPalette.ink).padding(1.5)
            }
    }
}

/// A warning, with the words the real one uses.
private struct SetupMacWarning: View {
    let minutes: Int
    let line: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(minutes) min left")
                .font(SundownType.figure(14))
                .monospacedDigit()
            if let line {
                Text(line).font(SundownType.strong(8)).lineLimit(2)
            }
        }
        .foregroundStyle(GettingStartedPalette.ink)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SundownPalette.nightPanel, in: .rect(cornerRadius: 9))
    }
}

/// The questions, drawn by the same form the lock uses, so what is shown here
/// is what this Mac asks.
private struct SetupMacQuestions: View {
    let gate: ReflectionGate
    let prompts: [ReflectionPrompt]

    /// The size the form is drawn at. A longer set is drawn smaller, so its
    /// buttons are on the screen too: the form takes about 116 points for each
    /// question and 76 for the rest.
    private var scale: CGFloat {
        min(0.46, 212 / (76 + 116 * CGFloat(prompts.count)))
    }

    var body: some View {
        ReflectionFormView(
            draft: ReflectionDraft(prompts: prompts),
            submitLabel: gate == .evening ? String(
                localized: "Save and close",
                comment: "Button that saves the evening answers."
            )
                : SunriseVoice.startTheDay,
            usesSolidPanels: false,
            isPreview: true,
            onSubmit: { _ in },
            onSkip: {}
        )
        .padding(.top, 36)
        .frame(width: 336 / scale, height: 212 / scale, alignment: .top)
        .scaleEffect(scale)
        .frame(width: 336, height: 212)
        .background(.black.opacity(gate == .evening ? 0 : 0.45))
        .disabled(true)
        .environment(\.colorScheme, .dark)
    }
}

/// The questions' two actions as plain words. A picture has nothing to press,
/// and real buttons there are disabled, which makes them too faint to read.
struct ReflectionPreviewActions: View {
    let submitLabel: String
    let skipLabel: String

    var body: some View {
        HStack(spacing: CurfewSpacing.large) {
            Text(submitLabel)
                .fontWeight(.medium)
                .foregroundStyle(SundownPalette.warmWhite)
                .padding(.horizontal, CurfewSpacing.large)
                .padding(.vertical, CurfewSpacing.small)
                .background(SundownPalette.warmWhite.opacity(0.14), in: Capsule())
            Text(skipLabel)
                .foregroundStyle(SundownPalette.supportingText)
        }
        .padding(.top, CurfewSpacing.xSmall)
    }
}
