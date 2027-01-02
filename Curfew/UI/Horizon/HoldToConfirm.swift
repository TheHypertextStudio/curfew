import SwiftUI

/// The timing of a hold to confirm, separate from the view so it can be
/// tested without UI. Pressing starts the fill; reaching `duration` confirms
/// once; letting go early cancels.
struct HoldToConfirmTimer: Equatable {
    let duration: TimeInterval
    private(set) var pressedAt: Date?
    private(set) var isConfirmed = false
    /// True after a press is released before reaching `duration`, so the button
    /// can show an in-place hold hint instead of failing silently on a click.
    private(set) var lastReleaseWasIncomplete = false

    init(duration: TimeInterval) {
        self.duration = max(duration, 0.05)
    }

    var isHolding: Bool {
        pressedAt != nil && !isConfirmed
    }

    /// Starts a hold. A repeated press while holding (key repeat) is ignored.
    mutating func press(at date: Date) {
        guard pressedAt == nil else { return }
        isConfirmed = false
        lastReleaseWasIncomplete = false
        pressedAt = date
    }

    /// Ends the hold. Before the duration this cancels; after it, the
    /// confirmation stands until ``reset()``. Returns true when this release
    /// is what confirmed the hold, because a busy main thread can skip every
    /// ``update(at:)`` between a long press and its release.
    @discardableResult
    mutating func release(at date: Date) -> Bool {
        let wasHolding = isHolding
        let confirmedByRelease = update(at: date)
        pressedAt = nil
        lastReleaseWasIncomplete = wasHolding && !confirmedByRelease
        return confirmedByRelease
    }

    /// The fill from 0 to 1.
    func progress(at date: Date) -> Double {
        if isConfirmed {
            return 1
        }
        guard let pressedAt else { return 0 }
        return min(max(date.timeIntervalSince(pressedAt) / duration, 0), 1)
    }

    /// Advances the hold; returns true exactly once, when it confirms.
    mutating func update(at date: Date) -> Bool {
        guard isHolding, progress(at: date) >= 1 else { return false }
        isConfirmed = true
        return true
    }

    /// Confirms without a hold, for VoiceOver and other assistive actions.
    /// Returns true if this call confirmed.
    mutating func confirmImmediately() -> Bool {
        guard !isConfirmed else { return false }
        isConfirmed = true
        return true
    }

    /// Back to rest, ready for the next hold.
    mutating func reset() {
        pressedAt = nil
        isConfirmed = false
        lastReleaseWasIncomplete = false
    }
}

/// A glass capsule that confirms only when held. It fills while held, shows
/// `holdingLabel` during the hold, and confirms at `duration`. Space or Return
/// held while focused does the same; VoiceOver's default action confirms
/// immediately. Confirmation gives sensory feedback.
extension EnvironmentValues {
    /// Hold and glass buttons stretch to the width they are offered, so a
    /// pair splits a column evenly and a single action spans it.
    @Entry var horizonButtonFillsWidth = false
    /// Suppresses the initial focus ring only inside compact menu popovers
    /// where the button is auto-focused on open; Tab navigation on Today and
    /// Lockout keeps a visible keyboard focus ring.
    @Entry var suppressHoldFocusRing = false
}

struct HoldToConfirmButton: View {
    /// The window's full-size capsule, or the menu card's compact one.
    enum Size {
        case regular
        case compact

        var fontSize: CGFloat {
            self == .regular ? 15 : 13
        }

        var padding: EdgeInsets {
            self == .regular
                ? EdgeInsets(
                    top: CurfewSpacing.medium, leading: CurfewSpacing.large,
                    bottom: CurfewSpacing.medium, trailing: CurfewSpacing.large
                )
                : EdgeInsets(top: 7, leading: 8, bottom: 7, trailing: 8)
        }
    }

    var label: String
    var holdingLabel: String
    var symbol: HorizonSymbol?
    var duration: TimeInterval = 1.1
    var prominent = false
    var size = Size.regular
    var action: () -> Void

    @State private var timer: HoldToConfirmTimer
    @State private var confirmations = 0
    @State private var isHovered = false
    @State private var showHoldHint = false
    @State private var rewindProgress: Double = 0
    @State private var nudgeOffset: CGFloat = 0
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.horizonButtonFillsWidth) private var fillsWidth
    @Environment(\.suppressHoldFocusRing) private var suppressFocusRing
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    init(
        _ label: String, holdingLabel: String, symbol: HorizonSymbol? = nil,
        duration: TimeInterval = 1.1, prominent: Bool = false, size: Size = .regular,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.holdingLabel = holdingLabel
        self.symbol = symbol
        self.duration = duration
        self.prominent = prominent
        self.size = size
        self.action = action
        _timer = State(initialValue: HoldToConfirmTimer(duration: duration))
    }

    var body: some View {
        let look = HorizonGlassLook.resolve(
            reduceTransparency: reduceTransparency, increaseContrast: contrast == .increased
        )
        TimelineView(.animation(paused: !timer.isHolding)) { context in
            let active = timer.isHolding ? timer.progress(at: context.date) : rewindProgress
            content(progress: active)
        }
        .horizonGlassBackground(in: Capsule(), look: look, prominent: prominent)
        .overlay {
            Capsule()
                .strokeBorder(
                    SundownPalette.warmWhite.opacity(
                        isHovered && isEnabled ? 0.34 : (prominent ? 0.24 : 0.16)
                    ),
                    lineWidth: 0.75
                )
        }
        .brightness(isHovered && isEnabled && !timer.isHolding ? 0.05 : 0)
        .scaleEffect(timer.isHolding && !reduceMotion ? 0.985 : 1.0)
        .offset(x: nudgeOffset)
        .clipShape(Capsule())
        .contentShape(Capsule())
        .opacity(isEnabled ? 1 : 0.58)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: timer.isHolding
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: isHovered
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: isFocused
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: showHoldHint
        )
        .onHover { isHovered = $0 }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in begin() }
                .onEnded { _ in end() }
        )
        .focusable(isEnabled)
        .focusEffectDisabled(suppressFocusRing)
        .focused($isFocused)
        .overlay {
            if isFocused, !suppressFocusRing {
                Capsule()
                    .strokeBorder(SundownPalette.warmWhite.opacity(0.9), lineWidth: 2)
            }
        }
        .onKeyPress(keys: [.space, .return], phases: [.down, .up]) { press in
            if press.phase == .up {
                end()
            } else {
                begin()
            }
            return .handled
        }
        .task(id: timer.isHolding) {
            while timer.isHolding, !Task.isCancelled {
                if timer.update(at: Date()) {
                    confirm()
                    return
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        .task(id: showHoldHint) {
            guard showHoldHint else { return }
            try? await Task.sleep(for: .seconds(1.6))
            showHoldHint = false
        }
        .sensoryFeedback(.levelChange, trigger: confirmations)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            guard isEnabled else { return }
            timer.reset()
            if timer.confirmImmediately() {
                confirm()
            }
        }
    }

    private var displayedLabel: String {
        if timer.isHolding {
            return holdingLabel
        }
        if showHoldHint {
            return "Hold to confirm"
        }
        return label
    }

    private func content(progress: Double) -> some View {
        HStack(spacing: size == .regular ? CurfewSpacing.small : 6) {
            if let symbol {
                symbol.image
            }
            Text(displayedLabel)
                .lineLimit(1)
                .contentTransition(.opacity)
        }
        .sundownFont(.button, size: size.fontSize)
        .frame(maxWidth: fillsWidth ? .infinity : nil)
        .padding(size.padding)
        .background(alignment: .leading) {
            GeometryReader { proxy in
                let baseAlpha = prominent ? 0.24 : 0.18
                let tipAlpha = prominent ? 0.42 : 0.34
                LinearGradient(
                    colors: [
                        SundownPalette.warmWhite.opacity(baseAlpha),
                        SundownPalette.warmWhite.opacity(tipAlpha)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: proxy.size.width * progress)
                .clipShape(Capsule())
            }
        }
        .clipShape(Capsule())
    }

    private func begin() {
        guard isEnabled, !timer.isHolding else { return }
        showHoldHint = false
        rewindProgress = 0
        if timer.isConfirmed {
            timer.reset()
        }
        timer.press(at: Date())
    }

    private func end() {
        let releaseDate = Date()
        let partial = timer.progress(at: releaseDate)
        let confirmedByRelease = timer.release(at: releaseDate)
        let incomplete = timer.lastReleaseWasIncomplete
        if timer.isConfirmed {
            timer.reset()
        }
        if confirmedByRelease {
            rewindProgress = 0
            confirm()
        } else if incomplete {
            showHoldHint = true
            rewindProgress = partial
            withAnimation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion)
            ) {
                rewindProgress = 0
            }
            if !reduceMotion {
                withAnimation(
                    CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion)
                ) {
                    nudgeOffset = 4
                }
                Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(
                        CurfewMotion.animation(.pageAdvance, reduceMotion: reduceMotion)
                    ) {
                        nudgeOffset = 0
                    }
                }
            }
            CurfewAccessibilityAnnouncer.shared.announce("Hold to confirm.")
        }
    }

    private func confirm() {
        confirmations += 1
        action()
    }
}
