import AppKit
import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// "Today" workspace destination. Displays the live Horizon sky and swaps
/// smoothly into the in-place Liquid Glass customization studio when requested.
struct TodayView: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var oneThingEditTrigger = 0

    var body: some View {
        ZStack {
            if model.isCustomizingTheme {
                HorizonCustomizationStudioView(
                    initialScene: model.customizationInitialScene
                )
                .transition(.opacity)
            } else {
                todayCanvas
                    .transition(.opacity)
            }
        }
        .animation(
            CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion),
            value: model.isCustomizingTheme
        )
        .toolbar {
            if !model.isCustomizingTheme {
                ToolbarSpacer(.flexible)
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.openCustomizationStudio(scene: .today)
                    } label: {
                        Label("Customize", horizonSymbol: .customize)
                    }
                    .help("Customize Today, Lock, and Sunrise")
                    .accessibilityHint("Opens the live theme customization studio.")
                    .accessibilityIdentifier("today-customize")
                }
            }
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }

    /// Computes safe layout insets so bottom Sunrise notices and the top
    /// Accessibility health banner never overlap Today's hero or actions.
    static func canvasSafeInsets(
        showsHealthBanner: Bool,
        showsShortcutNotice: Bool,
        showsWakeNotice: Bool
    ) -> HorizonSceneLayout.Insets {
        let top: CGFloat = showsHealthBanner ? 76 : 0
        let bottomNoticeCount = (showsShortcutNotice ? 1 : 0) + (showsWakeNotice ? 1 : 0)
        let bottom: CGFloat = switch bottomNoticeCount {
        case 2: 104
        case 1: 56
        default: 0
        }
        return HorizonSceneLayout.Insets(top: top, leading: 0, bottom: bottom, trailing: 0)
    }

    private var todayCanvas: some View {
        let showsWarning = model.showsHealthWarnings && !model.isAccessibilityTrusted
        let showsGranted = model.accessibilityJustGranted
        let showsShortcut = model.sunriseShortcutNotice != nil
        let showsWake = model.isEnforcementRunning && model.sunriseWakeNotice != nil
        let insets = Self.canvasSafeInsets(
            showsHealthBanner: showsWarning || showsGranted,
            showsShortcutNotice: showsShortcut,
            showsWakeNotice: showsWake
        )
        return TodaySundownView(
            horizon: model.horizonFrame,
            isDayRunning: model.isHorizonDayRunning,
            presentation: model.todayPresentation,
            oneThing: model.todaysOneThing,
            oneThingEditTrigger: oneThingEditTrigger,
            voice: model.voice,
            sceneLayout: model.restAppearance.sceneLayout,
            safeInsets: insets,
            showAccessibilityWarning: showsWarning,
            showAccessibilityGranted: showsGranted,
            onTurnOn: {
                if model.settings.hasCompletedInitialSetup {
                    model.start()
                } else {
                    model.showGettingStarted()
                }
            },
            onMoreTime: { model.confirmExtensionRequest() },
            onCallItADay: { model.callItADay() },
            onOneThingDone: { model.setOneThingDone($0) },
            onSaveOneThing: { model.saveTodaysOneThing($0) },
            onResolveAccessibility: { model.requestAccessibilityAccess() }
        )
        .background {
            Button("") { oneThingEditTrigger += 1 }
                .keyboardShortcut("t", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                SunriseShortcutNotice()
                SunriseWakeNotice()
            }
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: showsShortcut
            )
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: showsWake
            )
        }
    }
}
