import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// The theme editor's words: the names of the palettes, clock faces and
/// moments, kept together so rows and the spoken preview say the same thing.
enum RestAppearanceCopy {
    static func paletteName(_ palette: RestAppearancePreferences.Palette) -> String {
        switch palette {
        case .sundown: String(localized: "Sundown", comment: "Sky palette name.")
        case .warmAmber: String(localized: "Desert", comment: "Sky palette name.")
        case .coolTwilight: String(localized: "Polar", comment: "Sky palette name.")
        case .kyoto: String(localized: "Kyoto", comment: "Sky palette name.")
        case .pacificFog: String(localized: "Coast", comment: "Sky palette name.")
        case .forest: String(localized: "Forest", comment: "Sky palette name.")
        case .eclipse: String(localized: "Eclipse", comment: "Sky palette name.")
        case .aurora: String(localized: "Aurora", comment: "Sky palette name.")
        }
    }

    static func paletteSummary(_ palette: RestAppearancePreferences.Palette) -> String {
        switch palette {
        case .sundown: String(
                localized: "Clear blue days, gold evenings, an indigo night.",
                comment: "Sundown palette summary."
            )
        case .warmAmber: String(
                localized: "Dusty days, terracotta evenings, a warm dark night.",
                comment: "Desert palette summary."
            )
        case .coolTwilight: String(
                localized: "Cold teal days, rose evenings, a green-blue night.",
                comment: "Polar palette summary."
            )
        case .kyoto: String(
                localized: "Pale blossom days, vermilion dusk, a plum-ink night.",
                comment: "Kyoto palette summary."
            )
        case .pacificFog: String(
                localized: "Coastal slate days, misty peach dusk, an ocean night.",
                comment: "Pacific Fog palette summary."
            )
        case .forest: String(
                localized: "Sage days, pine evenings, and fireflies at night.",
                comment: "Forest palette summary."
            )
        case .eclipse: String(
                localized: "Cobalt days with a glowing corona before curfew.",
                comment: "Eclipse palette summary."
            )
        case .aurora: String(
                localized: "Glacial days with emerald ribbons after dark.",
                comment: "Aurora palette summary."
            )
        }
    }

    static func backgroundName(_ background: RestAppearancePreferences.Background) -> String {
        switch background {
        case .atmosphere: String(localized: "The sky", comment: "Rest screen background option.")
        case .solid: String(localized: "A solid color", comment: "Rest screen background option.")
        case .image: String(localized: "Your own image", comment: "Rest screen background option.")
        }
    }

    static func clockName(_ style: RestAppearancePreferences.ClockStyle) -> String {
        switch style {
        case .rounded: String(localized: "Rounded", comment: "Clock font style name.")
        case .standard: String(localized: "Standard", comment: "Clock font style name.")
        case .serif: String(localized: "Serif", comment: "Clock font style name.")
        }
    }

    static func positionName(_ position: RestAppearancePreferences.ClockPosition) -> String {
        switch position {
        case .center: String(localized: "Center", comment: "Clock position label.")
        case .upperCenter: String(localized: "Top", comment: "Clock position label.")
        case .lowerLeft: String(localized: "Lower left", comment: "Clock position label.")
        }
    }

    static func positionPhrase(_ position: RestAppearancePreferences.ClockPosition) -> String {
        switch position {
        case .center: String(localized: "in the center", comment: "Clock position phrase.")
        case .upperCenter: String(localized: "at the top", comment: "Clock position phrase.")
        case .lowerLeft: String(localized: "in the lower left", comment: "Clock position phrase.")
        }
    }

    static func layoutName(_ layout: RestAppearancePreferences.SceneLayout) -> String {
        switch layout {
        case .centered: String(localized: "Centered", comment: "Scene layout preset name.")
        case .editorialLeft: String(localized: "Editorial", comment: "Scene layout preset name.")
        case .cornerAnchor: String(localized: "Lower left", comment: "Scene layout preset name.")
        case .quietSplit: String(localized: "Split", comment: "Scene layout preset name.")
        }
    }

    /// The moment a line is said, in plain words.
    static func moment(_ line: VoicePack.Line) -> String {
        switch line {
        case .lockedHeadline: String(localized: "On the lock", comment: "Voice line moment label.")
        case .thirtyMinutes: String(
                localized: "30 minutes before curfew",
                comment: "Voice line moment label."
            )
        case .fifteenMinutes: String(
                localized: "15 minutes before curfew",
                comment: "Voice line moment label."
            )
        case .fiveMinutes: String(
                localized: "5 minutes before curfew",
                comment: "Voice line moment label."
            )
        case .lastMinute: String(
                localized: "In the last minute",
                comment: "Voice line moment label."
            )
        case .sunriseGreeting: String(
                localized: "Sunrise greeting",
                comment: "Voice line moment label."
            )
        case .sunriseQuestion: String(
                localized: "Sunrise question",
                comment: "Voice line moment label."
            )
        case .overrideQuestion: String(
                localized: "Asking for an override",
                comment: "Voice line moment label."
            )
        }
    }
}

/// One choice in a list of choices: its words, and a checkmark when chosen.
/// The whole row is the button; VoiceOver hears it as a selected option.
struct RestAppearanceChoiceRow<Leading: View>: View {
    let title: String
    let detail: String
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder var leading: Leading

    var body: some View {
        Button(action: action) {
            HStack(spacing: CurfewSpacing.medium) {
                leading
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(CurfewTheme.ink)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(CurfewTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: CurfewSpacing.medium)
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(CurfewTheme.accent)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The palette's four moments side by side, day, last hour, dusk and night,
/// as narrow bands in one thumbnail, so palettes differ at a glance.
struct RestPaletteSwatch: View {
    let palette: RestAppearancePreferences.Palette

    static let size = CGSize(width: 72, height: 40)

    /// Day, the last hour, dusk and night of a 7 AM to 6 PM day.
    static let moments: [HorizonFrame] = {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        return [5.5, 10.5, 11.4, 14.7].map { hours in
            HorizonMoment(
                now: start.addingTimeInterval(hours * 3600), dayStart: start,
                curfew: start.addingTimeInterval(11 * 3600),
                nextUnlock: start.addingTimeInterval(24 * 3600)
            ).frame
        }
    }()

    var body: some View {
        let band = Self.size.width / CGFloat(Self.moments.count)
        HStack(spacing: 0) {
            ForEach(Self.moments.indices, id: \.self) { index in
                // The middle of each moment's sky, where its light sits.
                HorizonStillSky(frame: Self.moments[index])
                    .frame(width: Self.size.height * 1.6, height: Self.size.height)
                    .frame(width: band, height: Self.size.height)
                    .clipped()
            }
        }
        .environment(\.horizonPalette, HorizonPalette(palette))
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(CurfewTheme.border, lineWidth: 0.5)
        }
        .accessibilityHidden(true)
    }
}

/// The three clock faces, each shown in its own face. Arrow keys and Tab
/// move between them; Space or Return chooses.
struct RestClockFacePicker: View {
    @Binding var selection: RestAppearancePreferences.ClockStyle

    var body: some View {
        HStack(spacing: CurfewSpacing.small) {
            ForEach(RestAppearancePreferences.ClockStyle.allCases, id: \.self) { style in
                face(style)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Clock style")
    }

    private func face(_ style: RestAppearancePreferences.ClockStyle) -> some View {
        let chosen = selection == style
        let shape = RoundedRectangle(cornerRadius: CurfewRadius.control, style: .continuous)
        return Button { selection = style } label: {
            VStack(spacing: 2) {
                Text("9:41")
                    .font(.system(size: 22, weight: .semibold, design: style.fontDesign))
                    .monospacedDigit()
                Text(RestAppearanceCopy.clockName(style))
                    .font(.caption)
                    .foregroundStyle(CurfewTheme.mutedInk)
            }
            .frame(width: 76, height: 54)
            .background(chosen ? CurfewTheme.surface : Color.clear, in: shape)
            .overlay {
                shape.strokeBorder(
                    chosen ? CurfewTheme.accent : CurfewTheme.border,
                    lineWidth: chosen ? 2 : 1
                )
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .foregroundStyle(CurfewTheme.ink)
        .accessibilityLabel(RestAppearanceCopy.clockName(style))
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("rest-clock-style-\(style.rawValue)")
    }
}

/// One line the person can rewrite: the moment it is said, the field with
/// the voice's own words as its placeholder, and a way back to them.
struct RestOwnWordsRow: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let line: VoicePack.Line
    /// Called when the field takes focus, so the preview can show this moment.
    var onFocus: (VoicePack.Line) -> Void = { _ in }
    /// Called when the person changes whether the screen saver shows the
    /// lock's own words.
    var onSaverChange: () -> Void = {}
    @State private var text = ""
    @FocusState private var focused: Bool

    private var builtIn: String {
        VoicePack(model.restAppearance.voice).line(line)
    }

    private var isCustom: Bool {
        model.restAppearance.customLines[line] != nil
    }

    private var limit: Int {
        VoiceCustomLines.maximumLength
    }

    var body: some View {
        LabeledContent {
            VStack(alignment: .leading, spacing: CurfewSpacing.small) {
                HStack(spacing: CurfewSpacing.small) {
                    field
                    reset
                }
                if line == .lockedHeadline, isCustom {
                    saverToggle
                        .transition(.opacity)
                }
            }
        } label: {
            Text(RestAppearanceCopy.moment(line))
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: isCustom
        )
        .onAppear { text = model.restAppearance.customLines[line] ?? "" }
        .onChange(of: model.restAppearance.customLines[line]) { _, updated in
            let expected = updated ?? ""
            if text != expected {
                text = expected
            }
        }
        .onChange(of: text) { _, value in save(value) }
        .onChange(of: focused) { _, isFocused in
            if isFocused {
                onFocus(line)
            }
        }
    }

    /// The person's words, left to right, with the count inside the field's
    /// end as the limit nears.
    private var field: some View {
        TextField(RestAppearanceCopy.moment(line), text: $text, prompt: Text(builtIn))
            .labelsHidden()
            .multilineTextAlignment(.leading)
            .textFieldStyle(.roundedBorder)
            .frame(width: 300)
            .overlay(alignment: .trailing) {
                if text.count >= limit - 10 {
                    Text("\(limit - text.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(CurfewTheme.mutedInk)
                        .padding(.trailing, CurfewSpacing.small)
                        .accessibilityLabel("\(limit - text.count) characters left")
                }
            }
            .focused($focused)
            .onSubmit { focused = false }
            .accessibilityLabel(RestAppearanceCopy.moment(line))
            .accessibilityHint("Leave empty to use “\(builtIn)”.")
            .accessibilityIdentifier("rest-own-words-\(line.rawValue)")
    }

    /// The way back to the voice's words: a small control at the row's end,
    /// there only once the line is the person's own. Its slot is kept so
    /// every field lines up.
    private var reset: some View {
        Button { text = "" } label: {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .font(.body)
                .foregroundStyle(CurfewTheme.mutedInk)
        }
        .buttonStyle(.borderless)
        .help("Use the built-in words")
        .accessibilityLabel("Use the built-in words")
        .accessibilityIdentifier("rest-own-words-reset-\(line.rawValue)")
        .opacity(isCustom ? 1 : 0)
        .disabled(!isCustom)
        .accessibilityHidden(!isCustom)
        .frame(width: 18)
    }

    private var saverToggle: some View {
        Toggle("Show them in the screen saver", isOn: Binding(
            get: { model.restAppearance.saverMessageEnabled },
            set: { shows in
                model.updateTheme { $0.saverMessageEnabled = shows }
                onSaverChange()
            }
        ))
        .toggleStyle(.checkbox)
        .accessibilityIdentifier("rest-saver-message")
    }

    private func save(_ value: String) {
        if value.count > limit {
            text = String(value.prefix(limit))
            return
        }
        model.updateTheme { $0.customLines = $0.customLines.setting(line, to: value) }
    }
}
