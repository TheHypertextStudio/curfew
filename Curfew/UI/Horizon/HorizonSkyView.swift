import CurfewAtmosphere
import SwiftUI

/// How the sky is drawn. On screen the Metal shader draws it; the headless
/// snapshot harness, which rasterises views without a GPU compositor, uses the
/// CPU reference renderer so captures show the real scene.
enum HorizonSkyRendering: Sendable {
    case shader
    case reference
}

extension EnvironmentValues {
    /// Which renderer ``HorizonSkyView`` uses. Defaults to the shader.
    @Entry var horizonSkyRendering: HorizonSkyRendering = .shader
    /// `true` while macOS has put displays to sleep so ambient sky animation pauses.
    @Entry var areDisplaysAsleep = false
}

/// The Horizon scene: hard-edged steps of light around the sun or moon over a
/// flat ground. Driven by a ``HorizonFrame`` from the model. The bands drift
/// 0.05 per second only while `isDayRunning` is true; they hold still when the
/// day is not running and under Reduce Motion.
///
/// This file is compiled into both the app and the screen saver bundle, so it
/// must depend only on SwiftUI and CurfewAtmosphere. The shader comes from the
/// bundled `HorizonSky.metallib`; if it cannot load, the CPU image is drawn.
struct HorizonSkyView: View {
    var frame: HorizonFrame
    var isDayRunning: Bool
    /// How the sky is quieted behind text at a given size; nothing by default.
    var hush: (CGSize) -> HorizonHush

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizonSkyRendering) private var rendering
    @Environment(\.horizonPalette) private var palette
    @Environment(\.areDisplaysAsleep) private var areDisplaysAsleep
    @State private var bands = HorizonBandPhase(anchor: Date(), isRunning: false)
    @State private var hushFrom: HorizonHush?
    @State private var hushTo: HorizonHush?
    @State private var hushStartedAt: Date?

    /// Mirrors `CurfewMotion.hushFade` and `CurfewMotion.reducedDuration` so
    /// this file stays self-contained inside the `CurfewScreenSaver` target.
    private static let hushFadeDuration = 0.40
    private static let hushReducedDuration = 0.15

    init(
        frame: HorizonFrame, isDayRunning: Bool,
        hush: @escaping (CGSize) -> HorizonHush = { _ in .none }
    ) {
        self.frame = frame
        self.isDayRunning = isDayRunning
        self.hush = hush
    }

    private var isRunning: Bool {
        HorizonBandPhase.isRunning(
            dayIsRunning: isDayRunning && !areDisplaysAsleep,
            reduceMotion: reduceMotion
        )
    }

    private var activeHushDuration: Double {
        reduceMotion ? Self.hushReducedDuration : Self.hushFadeDuration
    }

    private var isHushTransitioning: Bool {
        guard rendering == .shader, let startedAt = hushStartedAt else { return false }
        return Date().timeIntervalSince(startedAt) < activeHushDuration
    }

    var body: some View {
        GeometryReader { proxy in
            let targetHush = hush(proxy.size)
            TimelineView(.animation(
                minimumInterval: 1.0 / 30.0,
                paused: !isRunning && !isHushTransitioning
            )) { context in
                let activeHush = interpolatedHush(target: targetHush, at: context.date)
                scene(size: proxy.size, phase: bands.value(at: context.date), hush: activeHush)
            }
            .onChange(of: targetHush) { _, next in
                guard rendering == .shader else {
                    hushFrom = nil
                    hushTo = next
                    hushStartedAt = nil
                    return
                }
                let now = Date()
                hushFrom = interpolatedHush(target: hushTo ?? next, at: now)
                hushTo = next
                hushStartedAt = now
            }
        }
        .onAppear { bands = bands.updating(isRunning: isRunning, at: Date()) }
        .onChange(of: isRunning) { _, running in
            bands = bands.updating(isRunning: running, at: Date())
        }
        .accessibilityHidden(true)
    }

    private func interpolatedHush(target: HorizonHush, at now: Date) -> HorizonHush {
        guard rendering == .shader,
              let start = hushFrom,
              let destination = hushTo,
              let startedAt = hushStartedAt else {
            return target
        }
        let elapsed = max(0, now.timeIntervalSince(startedAt))
        let duration = activeHushDuration
        guard duration > 0, elapsed < duration else { return target }
        let linear = min(1, elapsed / duration)
        // Smooth ease-in-out cubic curve matching `CurfewMotion.hushFade`.
        let eased = linear * linear * (3 - 2 * linear)
        return HorizonHush.lerp(from: start, to: destination, amount: eased)
    }

    @ViewBuilder
    private func scene(size: CGSize, phase: Double, hush: HorizonHush) -> some View {
        switch rendering {
        case .shader where HorizonShaderLibrary.shared != nil:
            Rectangle()
                .fill(.black)
                .colorEffect(Self.shader(
                    frame: frame,
                    size: size,
                    phase: phase,
                    scale: displayScale,
                    palette: palette,
                    hush: hush
                ))
        case .shader, .reference:
            // Also the fallback when the bundled shader library cannot load.
            HorizonStillSky(frame: frame, bandPhase: phase, hush: hush)
        }
    }

    /// The SwiftUI shader for one frame in `palette`, from the bundled library.
    static func shader(
        frame: HorizonFrame, size: CGSize, phase: Double, scale: CGFloat,
        palette: HorizonPalette = .standard, hush: HorizonHush = .none
    ) -> Shader {
        let shape = hush.shaderShape
        let tone = hush.shaderTone
        return (HorizonShaderLibrary.shared?.library ?? .default).horizonSky(
            .float2(size),
            .float2(frame.sun.x, frame.sun.y),
            .float2(frame.moon.x, frame.moon.y),
            .float2(frame.sunWeight, frame.moonWeight),
            .float(frame.elevation),
            .float(phase),
            .float(frame.moonPhase),
            .float(scale),
            .float4(shape[0], shape[1], shape[2], shape[3]),
            .float4(tone[0], tone[1], tone[2], tone[3]),
            .floatArray(palette.shaderTable)
        )
    }
}
