import CurfewAtmosphere
import CurfewKit
import SwiftUI

extension EnvironmentValues {
    /// Closes the menu that hosts the status card. A SwiftUI control inside
    /// an `NSMenu` item does not end menu tracking on its own, so an action
    /// that hands off to a window or the lock has to close the menu itself.
    @Entry var dismissStatusMenu: @MainActor () -> Void = {}
}

/// The top of the menu bar menu: Today's sky running to the menu's edges
/// under the menu's own corners, with the countdown and its line, the one
/// thing, and the actions spanning the text column. All of it starts on the
/// leading edge of the native titles below.
struct MenuStatusCard: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.dismissStatusMenu) private var dismissMenu
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // MARK: Fit to the menu

    /// The menu's width, which the card sets.
    /// Wide enough for "15 more minutes" and "Call it a day" in equal halves.
    static let menuWidth: CGFloat = 336
    /// A view item spans the whole menu, so the sky does too.
    static let width: CGFloat = menuWidth
    /// A macOS 26 menu's corner radius.
    static let menuCornerRadius: CGFloat = 13
    /// The sky's top corners are the menu's corners.
    static let topCornerRadius: CGFloat = menuCornerRadius
    /// Where a native menu item's title starts, from the menu's edge.
    static let nativeTitleLeading: CGFloat = 16
    /// The card's padding on every side, so its text starts where the titles do.
    static let contentInset: CGFloat = nativeTitleLeading
    /// Native rows draw their highlight this far in from the menu edge; the
    /// notices under the sky and the gap above the first row use it too.
    static let nativeRowInset: CGFloat = 5

    // MARK: Type and rhythm

    private enum Metrics {
        static let numeral: CGFloat = 44
        static let statement: CGFloat = 20
        static let line: CGFloat = 13
        static let oneThing: CGFloat = 13
        /// The numerals' line box carries their descender; the line tucks
        /// into it so the visible gap matches the window's eighth of an em.
        static let numeralsToLine: CGFloat = -4
        static let statementToLine: CGFloat = 4
        /// Every group sits `contentInset` from the next, glyph to glyph, as
        /// the card's text sits from its edges. Text line boxes carry about
        /// 4 points of leading that a capsule's hard edge does not, so the
        /// gap into the actions is set wider to look the same.
        static let statusToOneThing: CGFloat = contentInset - 4
        static let toActions: CGFloat = contentInset - 1
        /// Each headline's line box leaves sky above its glyphs (measured on
        /// the rendered card); these put the glyphs' tops `contentInset`
        /// below the menu's top edge.
        static let countdownTop: CGFloat = contentInset - 11.5
        static let statementTop: CGFloat = contentInset - 3
        /// One compact action: 13-point label in 7 points of padding.
        static let actions: CGFloat = 30
        /// Two lines of the one thing.
        static let oneThingRow: CGFloat = 2 * oneThing * 1.3
    }

    /// The sky the card draws for `frame`: its colour and bands for the hour,
    /// without the sun or moon. The card has no open sky for them, so at
    /// some hour each would land on the text or an action.
    static func sky(for frame: HorizonFrame) -> HorizonFrame {
        var sky = frame
        sky.sunWeight = 0
        sky.moonWeight = 0
        return sky
    }

    /// The tallest card: countdown, line, a two-line one thing and actions.
    static var tallestCardHeight: CGFloat {
        Metrics.countdownTop + Metrics.numeral * 1.25 + Metrics.numeralsToLine
            + Metrics.line * 1.5 + Metrics.statusToOneThing + Metrics.oneThingRow
            + Metrics.toActions + Metrics.actions + contentInset
    }

    /// The full sky behind a card `height` tall: tall enough
    /// that its horizon falls on the card's bottom edge, so only sky shows.
    static func skySize(forCardHeight height: CGFloat) -> CGSize {
        CGSize(width: width, height: height / (1 - HorizonGeometry.horizon))
    }

    /// Where the card's text sits over a sky of `size`, measured up from the
    /// horizon on the card's bottom edge, each region as wide as its text
    /// can grow. The sky is quieted behind these, as Today's is.
    static func textRegions(in size: CGSize) -> TodayTextRegions {
        let height = Double(size.height)
        let width = Double(size.width)
        let inset = Double(contentInset)
        func region(bottom: Double, top: Double, to maxX: Double? = nil) -> HorizonUnitRegion {
            HorizonUnitRegion(
                minX: inset / width, maxX: min(1, (maxX ?? width - inset) / width),
                minY: HorizonGeometry.horizon + bottom / height,
                maxY: HorizonGeometry.horizon + top / height
            )
        }
        let actionsBottom = inset
        let actionsTop = actionsBottom + Double(Metrics.actions)
        let oneThingBottom = actionsTop + Double(Metrics.toActions)
        let oneThingTop = oneThingBottom + Double(Metrics.oneThingRow)
        let lineBottom = oneThingTop + Double(Metrics.statusToOneThing)
        let lineTop = lineBottom + Double(Metrics.line) * 1.5
        let numeralsBottom = lineTop + Double(Metrics.numeralsToLine)
        let numeralsTop = numeralsBottom + Double(Metrics.numeral) * 1.25
        return TodayTextRegions(
            numerals: region(
                bottom: numeralsBottom, top: numeralsTop,
                to: inset + Double(Metrics.numeral) * 2.8
            ),
            line: region(bottom: lineBottom, top: lineTop),
            oneThing: region(bottom: oneThingBottom, top: oneThingTop),
            actions: region(bottom: actionsBottom, top: actionsTop)
        )
    }

    var body: some View {
        VStack(spacing: CurfewSpacing.small) {
            card
            if model.presentedEnforcementHealth.compactPopoverMessage != nil
                || model.isPresenceCameraLive {
                VStack(spacing: CurfewSpacing.small) {
                    CompactEnforcementHealthWarning(
                        health: model.presentedEnforcementHealth,
                        onOpenSettings: {
                            dismissMenu()
                            model.settingsDestination = .general
                        },
                        onFix: {
                            dismissMenu()
                            model.requestAccessibilityAccess()
                        }
                    )
                    // Renders only while a capture session is live. The menu is
                    // where a user goes when they notice the system's green
                    // camera light and want to know which app turned it on.
                    CompactCameraLiveIndicator(isLive: model.isPresenceCameraLive) {
                        dismissMenu()
                        model.settingsDestination = .presence
                        model.openSettings()
                    }
                }
                .padding(.horizontal, Self.nativeRowInset)
                .transition(.opacity)
            }
        }
        .padding(.bottom, Self.nativeRowInset)
        .frame(width: Self.menuWidth)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.presentedEnforcementHealth.compactPopoverMessage != nil
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.isPresenceCameraLive
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("curfew-menu-status")
    }

    private var card: some View {
        let presentation = model.todayPresentation
        return VStack(alignment: .leading, spacing: 0) {
            status(presentation)
            if presentation.showsOneThing {
                MenuOneThingRow(
                    oneThing: model.todaysOneThing, voice: model.voice, size: Metrics.oneThing,
                    onDone: { model.setOneThingDone($0) },
                    onSave: { model.saveTodaysOneThing($0) }
                )
                .padding(.top, Metrics.statusToOneThing)
                .transition(.opacity)
                .accessibilitySortPriority(2)
            }
            if presentation.hasActions {
                actions(presentation)
                    .environment(\.horizonButtonFillsWidth, true)
                    .environment(\.suppressHoldFocusRing, true)
                    .padding(
                        .top,
                        presentation.showsOneThing
                            ? Metrics.toActions : Metrics.statusToOneThing
                    )
                    .transition(.opacity)
                    .accessibilitySortPriority(1)
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: presentation.showsOneThing
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: presentation.hasActions
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: presentation.headline
        )
        .foregroundStyle(SundownPalette.warmWhite)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Self.contentInset)
        .padding(.top, presentation.isCountdown ? Metrics.countdownTop : Metrics.statementTop)
        .padding(.bottom, Self.contentInset)
        .frame(width: Self.width)
        .background(alignment: .top) {
            GeometryReader { proxy in
                let sky = Self.skySize(forCardHeight: proxy.size.height)
                HorizonSkyView(
                    today: Self.sky(for: model.horizonFrame),
                    isDayRunning: model.isHorizonDayRunning,
                    palette: model.horizonPalette, regions: Self.textRegions(in:)
                )
                .frame(width: sky.width, height: sky.height)
            }
        }
        // The menu's corners above, square below where the native rows follow.
        .clipShape(UnevenRoundedRectangle(
            topLeadingRadius: Self.topCornerRadius, topTrailingRadius: Self.topCornerRadius,
            style: .continuous
        ))
        // A menu's window is never key, so controls would draw in their
        // inactive, washed-out state; the menu is the active surface while open.
        .environment(\.controlActiveState, .key)
        .accessibilityElement(children: .contain)
    }

    private func status(_ presentation: TodayPresentation) -> some View {
        VStack(
            alignment: .leading,
            spacing: presentation.isCountdown
                ? Metrics.numeralsToLine : Metrics.statementToLine
        ) {
            switch presentation.headline {
            case .countdown(let value):
                TodayCountdown(value: value, size: Metrics.numeral)
            case .statement(let text):
                Text(text)
                    .sundownFont(.headline, size: Metrics.statement)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let line = presentation.line {
                TodayLine(text: line, symbol: presentation.lineSymbol, size: Metrics.line)
                    .multilineTextAlignment(.leading)
            }
        }
        // One static text for the headline and its line, so VoiceOver reads
        // it as text, not a bare group.
        .accessibilityRepresentation {
            Text(presentation.spokenTime)
                .accessibilityAddTraits(.updatesFrequently)
        }
        .accessibilitySortPriority(3)
    }

    /// Side by side in equal halves of the text column, or stacked where two
    /// labels outgrow their halves.
    private func actions(_ presentation: TodayPresentation) -> some View {
        ViewThatFits(in: .horizontal) {
            actionPair(presentation, stacked: false)
            actionPair(presentation, stacked: true)
        }
    }

    private func actionPair(_ presentation: TodayPresentation, stacked: Bool) -> some View {
        TodayActions(
            presentation: presentation, voice: model.voice,
            holdDuration: CurfewAppModel.extensionConfirmationHoldSeconds,
            stacked: stacked, size: .compact, onTurnOn: turnOn,
            onMoreTime: { model.confirmExtensionRequest() },
            onCallItADay: {
                dismissMenu()
                model.callItADay()
            }
        )
    }

    private func turnOn() {
        dismissMenu()
        if model.settings.hasCompletedInitialSetup {
            model.start()
        } else {
            model.showGettingStarted()
        }
    }
}

private extension TodayPresentation {
    var hasActions: Bool {
        moreTime != nil || callsItADay || offersTurnOn
    }
}
