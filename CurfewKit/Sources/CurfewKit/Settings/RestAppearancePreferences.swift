import Foundation

/// Normalized appearance and opt-in Sunrise preferences that remain local to this Mac.
///
/// The theme lives here: the sky palette, the clock style and position, the
/// voice pack and the person's own words for the lines that carry the voice.
/// Every field decodes on its own, so older records load with new fields at
/// their defaults.
public nonisolated struct RestAppearancePreferences: Codable, Equatable, Sendable {
    public enum Background: String, Codable, Sendable {
        case atmosphere, solid, image
    }

    /// The sky. The stored names predate the palettes they now draw:
    /// `sundown` is Sundown, `warmAmber` is Desert, `coolTwilight` is Polar,
    /// so a choice made before the theme editor keeps its warm or cool mood.
    public enum Palette: String, Codable, Sendable, CaseIterable {
        case sundown, warmAmber, coolTwilight
        case kyoto, pacificFog, forest, eclipse, aurora

        /// Whether this sky palette is part of Curfew Plus.
        public var requiresPlus: Bool {
            switch self {
            case .sundown, .warmAmber, .coolTwilight: false
            case .kyoto, .pacificFog, .forest, .eclipse, .aurora: true
            }
        }

        /// Resolves a Plus-gated palette to `.sundown` when Plus is not active.
        public func effective(isPlusUnlocked: Bool) -> Self {
            requiresPlus && !isPlusUnlocked ? .sundown : self
        }
    }

    /// The voice pack, by its ``VoicePack/id``.
    public enum Voice: String, Codable, Sendable, CaseIterable {
        case standard = "default"
        case gentle, playful
    }

    public enum ClockStyle: String, Codable, Sendable, CaseIterable {
        case rounded, standard, serif
    }

    public enum ClockPosition: String, Codable, Sendable, CaseIterable {
        case center, upperCenter, lowerLeft
    }

    /// Unified constraint-based layout grammar shared by Today, Lockout,
    /// Sunrise, and the theme previews.
    public enum SceneLayout: String, Codable, Sendable, CaseIterable {
        case centered
        case editorialLeft
        case cornerAnchor
        case quietSplit
    }

    public let background: Background
    public let palette: Palette
    public let solidRed: Double
    public let solidGreen: Double
    public let solidBlue: Double
    public let clockStyle: ClockStyle
    public let clockPosition: ClockPosition
    public let sceneLayout: SceneLayout
    public let staticBackground: Bool
    public let voice: Voice
    /// The person's own words, laid over the voice pack.
    public let customLines: VoiceCustomLines
    public let ownedImageFilename: String?
    public let focalX: Double
    public let focalY: Double
    public let saverMessageEnabled: Bool
    /// When false (default), the resting lock screen omits "Unlocks at …" and
    /// reveals it on interaction, lead-in, or inside the override composer.
    public let showsUnlockTimeAtRest: Bool
    public let sunriseWakeEnabled: Bool
    /// Minutes of brightening before unlock. Zero wakes the Mac at unlock, so
    /// waking, unlocking and Sunrise happen together.
    public let sunriseLeadMinutes: Int
    public let sunriseOnBatteryEnabled: Bool

    public init(
        background: Background = .atmosphere,
        palette: Palette = .sundown,
        solidRed: Double = 0.06,
        solidGreen: Double = 0.07,
        solidBlue: Double = 0.15,
        clockStyle: ClockStyle = .rounded,
        clockPosition: ClockPosition = .center,
        sceneLayout: SceneLayout = .centered,
        staticBackground: Bool = false,
        voice: Voice = .standard,
        customLines: VoiceCustomLines = VoiceCustomLines(),
        ownedImageFilename: String? = nil,
        focalX: Double = 0.5,
        focalY: Double = 0.5,
        saverMessageEnabled: Bool = false,
        showsUnlockTimeAtRest: Bool = false,
        sunriseWakeEnabled: Bool = false,
        sunriseLeadMinutes: Int = 0,
        sunriseOnBatteryEnabled: Bool = false
    ) {
        let imageFilename = Self.validatedImageFilename(ownedImageFilename)
        self.background = background == .image && imageFilename == nil ? .atmosphere : background
        self.palette = palette
        self.solidRed = Self.unitValue(solidRed, fallback: 0.06)
        self.solidGreen = Self.unitValue(solidGreen, fallback: 0.07)
        self.solidBlue = Self.unitValue(solidBlue, fallback: 0.15)
        self.clockStyle = clockStyle
        self.clockPosition = clockPosition
        self.sceneLayout = sceneLayout
        self.staticBackground = staticBackground
        self.voice = voice
        self.customLines = customLines
        self.ownedImageFilename = imageFilename
        self.focalX = Self.unitValue(focalX, fallback: 0.5)
        self.focalY = Self.unitValue(focalY, fallback: 0.5)
        self.saverMessageEnabled = saverMessageEnabled
        self.showsUnlockTimeAtRest = showsUnlockTimeAtRest
        self.sunriseWakeEnabled = sunriseWakeEnabled
        self.sunriseLeadMinutes = min(60, max(0, sunriseLeadMinutes))
        self.sunriseOnBatteryEnabled = sunriseOnBatteryEnabled
    }

    /// Module-internal bridge from the validated export allowlist. Image pixels belong to
    /// that export, so preserving `.image` must not manufacture a local owned filename.
    init(presentationAppearance: RestCompanionExport.Appearance) {
        self.background = presentationAppearance.background
        self.palette = presentationAppearance.palette
        self.solidRed = presentationAppearance.solidRed
        self.solidGreen = presentationAppearance.solidGreen
        self.solidBlue = presentationAppearance.solidBlue
        self.clockStyle = presentationAppearance.clockStyle
        self.clockPosition = presentationAppearance.clockPosition
        self.sceneLayout = Self.migratedLayout(from: presentationAppearance.clockPosition)
        self.staticBackground = presentationAppearance.staticBackground
        self.voice = .standard
        self.customLines = VoiceCustomLines([.lockedHeadline: presentationAppearance.message])
        self.ownedImageFilename = nil
        self.focalX = presentationAppearance.focalX
        self.focalY = presentationAppearance.focalY
        self.saverMessageEnabled = false
        self.showsUnlockTimeAtRest = false
        self.sunriseWakeEnabled = false
        self.sunriseLeadMinutes = presentationAppearance.sunriseLeadMinutes
        self.sunriseOnBatteryEnabled = false
    }

    /// The person's own words on the lock, or empty. This is the line the
    /// screen saver may show under its clock, with consent.
    public var message: String {
        customLines[.lockedHeadline] ?? ""
    }

    /// The active voice: the chosen pack with the person's words over it.
    public var voicePack: VoicePack {
        VoicePack(voice).applying(customLines)
    }

    /// Returns a copy with only the Sunrise wake fields changed, preserving every theme choice.
    public func withSunriseWake(
        enabled: Bool? = nil,
        leadMinutes: Int? = nil,
        onBattery: Bool? = nil
    ) -> Self {
        Self(
            background: background,
            palette: palette,
            solidRed: solidRed,
            solidGreen: solidGreen,
            solidBlue: solidBlue,
            clockStyle: clockStyle,
            clockPosition: clockPosition,
            sceneLayout: sceneLayout,
            staticBackground: staticBackground,
            voice: voice,
            customLines: customLines,
            ownedImageFilename: ownedImageFilename,
            focalX: focalX,
            focalY: focalY,
            saverMessageEnabled: saverMessageEnabled,
            showsUnlockTimeAtRest: showsUnlockTimeAtRest,
            sunriseWakeEnabled: enabled ?? sunriseWakeEnabled,
            sunriseLeadMinutes: leadMinutes ?? sunriseLeadMinutes,
            sunriseOnBatteryEnabled: onBattery ?? sunriseOnBatteryEnabled
        )
    }

    private enum CodingKeys: String, CodingKey {
        case background, palette, solidRed, solidGreen, solidBlue
        case clockStyle, clockPosition, sceneLayout, staticBackground, voice, customLines
        case ownedImageFilename
        case focalX, focalY, saverMessageEnabled, showsUnlockTimeAtRest
        case sunriseWakeEnabled, sunriseLeadMinutes, sunriseOnBatteryEnabled
        /// Before the theme editor, the person's words on the lock were a
        /// free-text "personal message". Read only, to migrate it.
        case message
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(background, forKey: .background)
        try container.encode(palette, forKey: .palette)
        try container.encode(solidRed, forKey: .solidRed)
        try container.encode(solidGreen, forKey: .solidGreen)
        try container.encode(solidBlue, forKey: .solidBlue)
        try container.encode(clockStyle, forKey: .clockStyle)
        try container.encode(clockPosition, forKey: .clockPosition)
        try container.encode(sceneLayout, forKey: .sceneLayout)
        try container.encode(staticBackground, forKey: .staticBackground)
        try container.encode(voice, forKey: .voice)
        try container.encode(customLines, forKey: .customLines)
        try container.encodeIfPresent(ownedImageFilename, forKey: .ownedImageFilename)
        try container.encode(focalX, forKey: .focalX)
        try container.encode(focalY, forKey: .focalY)
        try container.encode(saverMessageEnabled, forKey: .saverMessageEnabled)
        try container.encode(showsUnlockTimeAtRest, forKey: .showsUnlockTimeAtRest)
        try container.encode(sunriseWakeEnabled, forKey: .sunriseWakeEnabled)
        try container.encode(sunriseLeadMinutes, forKey: .sunriseLeadMinutes)
        try container.encode(sunriseOnBatteryEnabled, forKey: .sunriseOnBatteryEnabled)
    }

    /// Missing or malformed fields migrate independently, retaining valid sibling choices.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedPosition = (try? container.decode(
            ClockPosition.self, forKey: .clockPosition
        )) ?? .center
        let decodedLayout = (try? container.decode(SceneLayout.self, forKey: .sceneLayout))
            ?? Self.migratedLayout(from: decodedPosition)
        self.init(
            background: (try? container.decode(Background.self, forKey: .background)) ??
                .atmosphere,
            palette: (try? container.decode(Palette.self, forKey: .palette)) ?? .sundown,
            solidRed: (try? container.decode(Double.self, forKey: .solidRed)) ?? 0.06,
            solidGreen: (try? container.decode(Double.self, forKey: .solidGreen)) ?? 0.07,
            solidBlue: (try? container.decode(Double.self, forKey: .solidBlue)) ?? 0.15,
            clockStyle: (try? container.decode(ClockStyle.self, forKey: .clockStyle)) ?? .rounded,
            clockPosition: decodedPosition,
            sceneLayout: decodedLayout,
            staticBackground: (try? container.decode(Bool.self, forKey: .staticBackground)) ??
                false,
            voice: (try? container.decode(Voice.self, forKey: .voice)) ?? .standard,
            customLines: Self.decodeCustomLines(from: container),
            ownedImageFilename: try? container.decode(String.self, forKey: .ownedImageFilename),
            focalX: (try? container.decode(Double.self, forKey: .focalX)) ?? 0.5,
            focalY: (try? container.decode(Double.self, forKey: .focalY)) ?? 0.5,
            saverMessageEnabled: (try? container.decode(Bool.self, forKey: .saverMessageEnabled)) ??
                false,
            showsUnlockTimeAtRest: (try? container.decode(
                Bool.self,
                forKey: .showsUnlockTimeAtRest
            )) ?? false,
            sunriseWakeEnabled: (try? container.decode(Bool.self, forKey: .sunriseWakeEnabled)) ??
                false,
            sunriseLeadMinutes: (try? container.decode(Int.self, forKey: .sunriseLeadMinutes)) ??
                0,
            sunriseOnBatteryEnabled: (try? container.decode(
                Bool.self,
                forKey: .sunriseOnBatteryEnabled
            )) ?? false
        )
    }

    /// The person's own words, with an older free-text message carried into
    /// the lock's headline when they have not written one there.
    private static func decodeCustomLines(
        from container: KeyedDecodingContainer<CodingKeys>
    ) -> VoiceCustomLines {
        let lines = (try? container.decode(VoiceCustomLines.self, forKey: .customLines))
            ?? VoiceCustomLines()
        guard lines[.lockedHeadline] == nil,
              let message = try? container.decode(String.self, forKey: .message)
        else { return lines }
        return lines.setting(.lockedHeadline, to: message)
    }

    private static func migratedLayout(from position: ClockPosition) -> SceneLayout {
        switch position {
        case .lowerLeft: .cornerAnchor
        case .center, .upperCenter: .centered
        }
    }

    private static func unitValue(_ value: Double, fallback: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : fallback
    }

    private static func validatedImageFilename(_ filename: String?) -> String? {
        guard let filename else { return nil }
        let parts = filename.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              ["jpg", "png", "heic"].contains(String(parts[1])),
              let identifier = UUID(uuidString: String(parts[0])),
              identifier.uuidString.lowercased() == parts[0].lowercased()
        else { return nil }
        return filename
    }
}
