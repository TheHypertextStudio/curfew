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

    private var todayCanvas: some View {
        TodaySundownView(
            horizon: model.horizonFrame,
            isDayRunning: model.isHorizonDayRunning,
            presentation: model.todayPresentation,
            oneThing: model.todaysOneThing,
            oneThingEditTrigger: oneThingEditTrigger,
            voice: model.voice,
            sceneLayout: model.restAppearance.sceneLayout,
            showAccessibilityWarning: model.showsHealthWarnings && !model.isAccessibilityTrusted,
            showAccessibilityGranted: model.accessibilityJustGranted,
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
        }
    }
}
