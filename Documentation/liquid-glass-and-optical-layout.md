# Liquid Glass and optical layout

Standards for typography geometry, spacing, corner concentricity, and macOS 26
Liquid Glass surfaces across Today, Lockout, Sunrise, overlays, and the
customization studio.

## Optical typography and layout

Every display lockup uses real CoreText glyph metrics from
`HorizonOpticalMetrics` (`CurfewKit/Sources/CurfewAtmosphere/HorizonOpticalMetrics.swift`)
instead of fixed font-size multipliers or literal space characters.

1. **Tight cap-height hero frames.**
   Display numerals such as `9:41` and `2:30` carry no descenders. Sizing a
   `hero` slot from `lineHeight` or `fontSize * 1.15` leaves 20 to 25% empty
   space beneath the baseline. Use `opticalHeroHeight(fontSize:style:)` (derived
   from `capHeight` for the active `ClockStyle` design) and shift the text by
   `opticalCenterOffsetY` so the inked numerals sit centered inside the slot.
2. **Separate `displayGap` from `sectionGap`.**
   Use `displayGap` (`opticalDisplayGap(clockSize:)`, roughly `10–18 pt`) only
   between tightly coupled display pairs (`.hero` and `.supporting`). Keep the
   wider `sectionGap` (`12–28 pt`) between independent interactive groups.
3. **Optical AM/PM lockup.**
   Never separate clock numerals and day period with a literal `" "` inside
   concatenated `Text`. Place `LockClockText.parts(date)` inside an
   `HStack(alignment: .firstTextBaseline, spacing: max(4, baseFontSize * 0.055))`
   so leading-period locales stay ordered and `PM` remains locked beside `9:41`
   across `Rounded`, `Standard`, and `Serif`.
4. **Scaled slot heights up to 200% Dynamic Type.**
   Never hardcode slot heights for interactive rows like `OneThingView`. Pass
   the real Dynamic Type scale (not capped at `1.6`) into
   `HorizonOpticalMetrics.oneThingSlotHeight(fontSize:dynamicTypeScale:)` so
   text never overflows its slot or leaks outside its `HorizonHush` contrast
   region.

## Liquid Glass meta (macOS 26 HIG)

1. **Control layer only.**
   Apply `.glassEffect(...)` only to floating controls, toolbars, capsules, and
   compact floating panels above the Horizon sky. Never apply glass to long
   reading lists, forms, or tables.
2. **Single glass layer and container spacing.**
   Group adjacent or morphing glass elements inside one
   `GlassEffectContainer(spacing: 12...24)` so the GPU evaluates them as a
   shared optical surface and `.glassEffectID(_:in:)` morphs smoothly between
   them. Never nest `.glassEffect` inside `.glassEffect`. Separate elements
   inside a glass container with `0.5 pt` hairlines or flat low-opacity fills
   (`warmWhite.opacity(0.06...0.18)`).
3. **Concentric corner geometry.**
   Derive every nested corner radius from its enclosing container and inset via
   `HorizonOpticalMetrics.concentricRadius(outer:inset:)` (`max(0, outer - inset)`)
   with `style: .continuous` curvature (or SwiftUI 26 `ConcentricRectangle`).
   Never choose inner and outer radii independently.
4. **Color and tint discipline.**
   Let the sky provide the color. Keep secondary controls untinted
   (`.regular.interactive()`) and reserve `.tint(...)` strictly for the one
   primary action (`End day`, `Start the day`, `Done`) or an active semantic
   state (such as a completed ember ring). Do not draw opaque backing fills
   underneath `.glassEffect`.
5. **`.regular` vs. `.clear` and accessibility fallbacks.**
   Use `.regular` by default so macOS adjusts luminosity automatically across
   day, dusk, and night skies. Use `.clear` only over controlled dark media
   where legibility is guaranteed. Route every glass surface through
   `HorizonGlassLook.surfaceFill(_:elevation:)` so Reduce Transparency renders a
   sky-harmonized solid panel darkened iteratively to clear a `7:1` AAA floor
   for `warmWhite` across noon, dusk, dawn, and night. Increase Contrast adds a
   `1 pt` outline, and Reduce Motion uses `0.15 s` opacity crossfades with no
   spark bursts, elastic drags, or star twinkle.

## Sky field, local hush, and starfield parity

1. **Glass-slot exclusion.**
   `HorizonSceneFrames.legibility(in:skySize:padding:)` exports only unbacked
   sky-text slots (`.hero`, `.supporting`, `.oneThing`). Glass-backed slots
   (`.actions`, `.panel`, `.footer`) own their own contrast and are excluded so
   the hush dome never stretches over the moon in `editorialLeft`, `quietSplit`,
   or `lock-type`.
2. **Flat-top local `toneWeight`.**
   `HorizonHush.toneWeight(at:aspect:)` holds `1.0` everywhere inside the text
   block core (keeping WCAG proofs exact) and fades to `0` outside so distant
   daylight solar rings stay crisp instead of collapsing globally.
3. **Tight disc feather.**
   `discVisibility(at:aspect:)` feathers across `0...0.24` rather than
   `0...0.55` so an adjacent moon or sun is never clipped into a partial slice.
4. **Deterministic night starfield.**
   Both `HorizonField.swift` and `HorizonSky.metal` render the same hash-grid
   starfield above `HorizonGeometry.horizon` below `elevation < -0.10` using
   `1 - smoothstep(-0.38, -0.10, elevation)`. Stars mask away from the horizon,
   the moon halo, and hushed text cores.

## Surface differentiation and full-bleed studio

1. **Borderless One Thing at rest.**
   `OneThingView` floats directly on the sky without a dark lozenge shell so
   intentions never look like `HoldToConfirmButton` capsules. Hovering reveals a
   quiet glass halo, a fixed trailing `24 pt` slot prevents reflow jitter, and
   ticking the commitment ring triggers an ember fill, `"Done"` sublabel,
   sensory feedback, and an 8-spark `Canvas` burst (suppressed under Reduce
   Motion).
2. **Single-surface Sunrise.**
   The Sunrise composer uses one Liquid Glass container divided internally by a
   `0.5 pt` hairline, natural metadata (`"Yesterday at 6:02 PM"` and
   `"Good, 4/5"` without middle dots or pill badges), and an airy writing zone
   that draws a quiet focus rim only when active.
3. **Full-bleed Customization Studio.**
   `HorizonCustomizationStudioView` renders `CustomizationLiveCanvas`
   edge-to-edge behind floating Liquid Glass bars, solves scene layouts with
   `safeInsets`, syncs Voice tray quotes to the active scene, and supports
   direct celestial drag plus inline headline editing.

See [motion and transitions](motion-and-transitions.md) for animation tokens
and [lockout experience design](lockout-experience-design.md) for rest-screen
continuity rules.
