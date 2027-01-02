import Foundation

// MARK: - Extended palettes (Curfew Plus)

public extension HorizonPalette {
    /// Kyoto: pale blossom daylight, indigo-plum and sakura-rose dusk, and a
    /// warm parchment moon.
    static let kyoto = HorizonPalette(
        day: [
            HorizonRGB(0.22, 0.34, 0.54), HorizonRGB(0.42, 0.54, 0.74),
            HorizonRGB(0.68, 0.74, 0.86), HorizonRGB(0.92, 0.84, 0.88),
            HorizonRGB(0.99, 0.93, 0.94)
        ],
        lastHour: [
            HorizonRGB(0.16, 0.12, 0.28), HorizonRGB(0.34, 0.16, 0.36),
            HorizonRGB(0.64, 0.24, 0.42), HorizonRGB(0.90, 0.44, 0.56),
            HorizonRGB(1.0, 0.78, 0.80)
        ],
        dusk: [
            HorizonRGB(0.065, 0.055, 0.16), HorizonRGB(0.15, 0.09, 0.26),
            HorizonRGB(0.34, 0.13, 0.32), HorizonRGB(0.66, 0.22, 0.36),
            HorizonRGB(0.94, 0.50, 0.58)
        ],
        night: [
            HorizonRGB(0.032, 0.028, 0.072), HorizonRGB(0.068, 0.052, 0.125),
            HorizonRGB(0.13, 0.088, 0.20), HorizonRGB(0.21, 0.13, 0.27),
            HorizonRGB(0.33, 0.19, 0.35)
        ],
        grounds: [
            HorizonRGB(0.13, 0.11, 0.18), HorizonRGB(0.11, 0.068, 0.13),
            HorizonRGB(0.06, 0.036, 0.085), HorizonRGB(0.018, 0.014, 0.036)
        ],
        moonLit: HorizonRGB(0.98, 0.93, 0.89), moonDark: HorizonRGB(0.20, 0.14, 0.26)
    )

    /// Pacific Fog: muted coastal slate daylight, misty peach last hour, and a
    /// deep ocean night.
    static let pacificFog = HorizonPalette(
        day: [
            HorizonRGB(0.19, 0.29, 0.37), HorizonRGB(0.32, 0.42, 0.49),
            HorizonRGB(0.48, 0.57, 0.63), HorizonRGB(0.68, 0.73, 0.76),
            HorizonRGB(0.86, 0.88, 0.89)
        ],
        lastHour: [
            HorizonRGB(0.16, 0.22, 0.30), HorizonRGB(0.29, 0.35, 0.43),
            HorizonRGB(0.52, 0.47, 0.49), HorizonRGB(0.80, 0.61, 0.53),
            HorizonRGB(0.96, 0.84, 0.74)
        ],
        dusk: [
            HorizonRGB(0.07, 0.11, 0.17), HorizonRGB(0.14, 0.20, 0.28),
            HorizonRGB(0.28, 0.31, 0.38), HorizonRGB(0.54, 0.43, 0.43),
            HorizonRGB(0.80, 0.60, 0.52)
        ],
        night: [
            HorizonRGB(0.025, 0.045, 0.075), HorizonRGB(0.05, 0.085, 0.13),
            HorizonRGB(0.09, 0.14, 0.20), HorizonRGB(0.14, 0.20, 0.27),
            HorizonRGB(0.21, 0.28, 0.35)
        ],
        grounds: [
            HorizonRGB(0.09, 0.14, 0.18), HorizonRGB(0.08, 0.11, 0.16),
            HorizonRGB(0.04, 0.06, 0.10), HorizonRGB(0.015, 0.025, 0.04)
        ],
        moonLit: HorizonRGB(0.89, 0.92, 0.94), moonDark: HorizonRGB(0.14, 0.20, 0.27)
    )

    /// Forest: sage daylight, cedar and pine dusk, and deep moss night.
    static let forest = HorizonPalette(
        day: [
            HorizonRGB(0.14, 0.29, 0.24), HorizonRGB(0.25, 0.44, 0.35),
            HorizonRGB(0.42, 0.59, 0.48), HorizonRGB(0.66, 0.76, 0.64),
            HorizonRGB(0.90, 0.92, 0.82)
        ],
        lastHour: [
            HorizonRGB(0.09, 0.19, 0.16), HorizonRGB(0.19, 0.31, 0.24),
            HorizonRGB(0.41, 0.44, 0.28), HorizonRGB(0.73, 0.58, 0.31),
            HorizonRGB(0.96, 0.84, 0.52)
        ],
        dusk: [
            HorizonRGB(0.04, 0.10, 0.09), HorizonRGB(0.09, 0.18, 0.15),
            HorizonRGB(0.20, 0.28, 0.21), HorizonRGB(0.44, 0.39, 0.25),
            HorizonRGB(0.74, 0.58, 0.35)
        ],
        night: [
            HorizonRGB(0.018, 0.042, 0.036), HorizonRGB(0.032, 0.075, 0.060),
            HorizonRGB(0.060, 0.13, 0.10), HorizonRGB(0.095, 0.19, 0.14),
            HorizonRGB(0.15, 0.28, 0.19)
        ],
        grounds: [
            HorizonRGB(0.05, 0.11, 0.08), HorizonRGB(0.05, 0.09, 0.07),
            HorizonRGB(0.028, 0.05, 0.04), HorizonRGB(0.01, 0.022, 0.018)
        ],
        moonLit: HorizonRGB(0.92, 0.95, 0.84), moonDark: HorizonRGB(0.10, 0.19, 0.14)
    )

    /// Eclipse: deep cobalt day that darkens sharply toward dusk for the
    /// desktop widget's solar corona ring during warning.
    static let eclipse = HorizonPalette(
        day: [
            HorizonRGB(0.08, 0.19, 0.42), HorizonRGB(0.18, 0.33, 0.58),
            HorizonRGB(0.36, 0.50, 0.72), HorizonRGB(0.62, 0.72, 0.86),
            HorizonRGB(0.90, 0.93, 0.96)
        ],
        lastHour: [
            HorizonRGB(0.07, 0.08, 0.22), HorizonRGB(0.18, 0.12, 0.30),
            HorizonRGB(0.42, 0.18, 0.30), HorizonRGB(0.78, 0.34, 0.20),
            HorizonRGB(0.98, 0.72, 0.36)
        ],
        dusk: [
            HorizonRGB(0.03, 0.03, 0.09), HorizonRGB(0.08, 0.06, 0.16),
            HorizonRGB(0.22, 0.11, 0.20), HorizonRGB(0.58, 0.22, 0.16),
            HorizonRGB(0.98, 0.62, 0.28)
        ],
        night: [
            HorizonRGB(0.015, 0.015, 0.045), HorizonRGB(0.03, 0.03, 0.09),
            HorizonRGB(0.07, 0.065, 0.15), HorizonRGB(0.12, 0.10, 0.22),
            HorizonRGB(0.19, 0.15, 0.30)
        ],
        grounds: [
            HorizonRGB(0.04, 0.06, 0.14), HorizonRGB(0.04, 0.03, 0.08),
            HorizonRGB(0.02, 0.015, 0.04), HorizonRGB(0.008, 0.008, 0.02)
        ],
        moonLit: HorizonRGB(0.96, 0.90, 0.78), moonDark: HorizonRGB(0.06, 0.05, 0.12)
    )

    /// Aurora: glacial blue daylight turning to emerald-teal dusk and night
    /// paired with soft ribbon accents on the desktop widget.
    static let aurora = HorizonPalette(
        day: [
            HorizonRGB(0.07, 0.24, 0.44), HorizonRGB(0.16, 0.42, 0.62),
            HorizonRGB(0.38, 0.64, 0.78), HorizonRGB(0.68, 0.84, 0.92),
            HorizonRGB(0.92, 0.97, 0.99)
        ],
        lastHour: [
            HorizonRGB(0.11, 0.15, 0.36), HorizonRGB(0.22, 0.26, 0.52),
            HorizonRGB(0.44, 0.38, 0.66), HorizonRGB(0.74, 0.56, 0.74),
            HorizonRGB(0.98, 0.84, 0.84)
        ],
        dusk: [
            HorizonRGB(0.03, 0.06, 0.16), HorizonRGB(0.06, 0.14, 0.28),
            HorizonRGB(0.12, 0.26, 0.38), HorizonRGB(0.22, 0.46, 0.52),
            HorizonRGB(0.42, 0.72, 0.66)
        ],
        night: [
            HorizonRGB(0.015, 0.035, 0.075), HorizonRGB(0.025, 0.065, 0.12),
            HorizonRGB(0.045, 0.12, 0.18), HorizonRGB(0.075, 0.20, 0.24),
            HorizonRGB(0.13, 0.34, 0.31)
        ],
        grounds: [
            HorizonRGB(0.03, 0.09, 0.16), HorizonRGB(0.04, 0.06, 0.15),
            HorizonRGB(0.018, 0.03, 0.08), HorizonRGB(0.006, 0.015, 0.03)
        ],
        moonLit: HorizonRGB(0.89, 0.98, 0.95), moonDark: HorizonRGB(0.08, 0.16, 0.22)
    )
}
