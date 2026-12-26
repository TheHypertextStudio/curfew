import CoreGraphics
import CurfewAtmosphere
import Foundation

/// Setup's opening: the last sun crosses a wall while someone types, the Mac
/// becomes the only light in the room, and at curfew it locks.
///
/// Flat shapes with hard edges, like the rest of Curfew's sky, as a pure
/// function of the seconds since it began. The screen's own sky is drawn
/// between ``room(at:)`` and ``document(at:)`` by the app's sky view.
enum SetupRoomScene {
    fileprivate typealias Shape = SetupRoomShape
    fileprivate typealias Point = SetupRoomShape.Point

    /// The edge where the table meets the wall.
    private static let table = -0.295
    private static let screenCenter = Point(0.235, -0.135)
    private static let screenHalf = Point(0.208, 0.138)
    private static let screenRadius = 0.012

    /// The Mac's screen in the design window.
    static let screen: CGRect = {
        let corner = Shape.place(screenCenter + Point(-screenHalf.x, screenHalf.y))
        return CGRect(
            x: corner.x, y: corner.y,
            width: screenHalf.x * 2 * Shape.design.height,
            height: screenHalf.y * 2 * Shape.design.height
        )
    }()

    static let screenCornerRadius = screenRadius * SetupRoomShape.design.height

    /// Everything in the room but what is on the Mac's screen, back to front.
    static func room(at time: Double) -> [SetupRoomLayer] {
        let light = SetupRoomLight(time)
        return wall(light) + tabletop(light) + mug(light) + mac(light)
    }

    /// The page being written, until the Mac locks.
    static func document(at time: Double) -> [SetupRoomLayer] {
        let opacity = 1 - SetupOpening.smoothstep(
            SetupOpening.locks,
            SetupOpening.locks + 0.25,
            time
        )
        guard opacity > 0 else { return [] }
        func part(_ color: HorizonRGB, _ center: Point, _ half: Point, _ radius: Double)
            -> SetupRoomLayer {
            SetupRoomLayer(color: color, opacity: opacity, outlines: [
                Shape.outline(Shape.box(screenCenter + center, half, radius: radius))
            ])
        }
        let paper = HorizonRGB(0.985, 0.965, 0.93)
        let lines = (0 ..< 6).compactMap { index -> SetupRoomLayer? in
            let typed = min(max((time - 0.4 - Double(index) * 0.75) / 0.9, 0), 1)
            guard typed > 0 else { return nil }
            let width = (0.066 + 0.040 * Shape.noise(index + 2)) * typed
            return part(
                HorizonRGB(0.80, 0.755, 0.70),
                Point(-0.128 + width, 0.024 - Double(index) * 0.0175), Point(width, 0.0032), 0.002
            )
        }
        return [
            part(paper, Point(-0.02, -0.012), Point(0.130, 0.092), 0.006),
            part(HorizonRGB(0.915, 0.885, 0.845), Point(-0.02, 0.072), Point(0.130, 0.008), 0.004),
            part(HorizonRGB(0.18, 0.17, 0.34), Point(-0.083, 0.044), Point(0.045, 0.0055), 0.003)
        ] + lines
    }

    /// The colour the layers give one place in the design window.
    static func color(at point: CGPoint, in layers: [SetupRoomLayer]) -> HorizonRGB {
        layers.reduce(HorizonRGB(0, 0, 0)) { color, layer in
            let inside = ([layer.outlines] + layer.clips).allSatisfy { group in
                group.contains { contains(point, $0) }
            }
            return inside ? color.mixed(with: layer.color, layer.opacity) : color
        }
    }

    private static func contains(_ point: CGPoint, _ outline: [CGPoint]) -> Bool {
        var inside = false
        var previous = outline.last ?? point
        for corner in outline {
            if (corner.y > point.y) != (previous.y > point.y),
               point.x < (previous.x - corner.x) * (point.y - corner.y)
               / (previous.y - corner.y) + corner.x {
                inside.toggle()
            }
            previous = corner
        }
        return inside
    }
}

// MARK: The parts of the room

private extension SetupRoomScene {
    static func layer(_ color: HorizonRGB, _ opacity: Double = 1, _ shape: [Point])
        -> SetupRoomLayer {
        SetupRoomLayer(color: color, opacity: opacity, outlines: [Shape.outline(shape)])
    }

    static func wall(_ light: SetupRoomLight) -> [SetupRoomLayer] {
        // The sun's glow on the wall, in five steps.
        let glow = (1 ... 5).map { step in
            let level = Double(step) / 6
            return SetupRoomLayer(
                color: light.wall.mixed(with: light.sun, 0.30 * level * (1 - light.night)),
                outlines: light.sunLean.outlines([Shape.circle(radius: -log(level) / 2.4)])
            )
        }
        let bare = [layer(light.wall, 1, Shape.box(.zero, Point(3, 2)))] + glow
        let panes = light.sunLean.outlines(Shape.panes)
        let strength = light.sunStrength
        let sunlight = SetupRoomLayer(color: light.sun, opacity: strength, outlines: panes)

        // The plant stands in the light: the wall again, with a little sun.
        let plant = light.sunLean.outlines(Shape.plant(sway: 0.018 * sin(light.time * 1.2)))
        var shadow = strength > 0 ? bare : []
        for index in shadow.indices {
            shadow[index].clips = [panes, plant]
        }
        let dimmed = SetupRoomLayer(
            color: light.sun, opacity: strength * 0.24, outlines: panes, clips: [plant]
        )
        let moonlight = SetupRoomLayer(
            color: HorizonRGB(0.115, 0.125, 0.33), opacity: light.moon,
            outlines: SetupRoomLean(center: Point(-0.16, 0.13), slant: 0.34, squash: 1.08)
                .outlines(Shape.panes)
        )
        let dawn = SetupRoomLayer(
            color: HorizonRGB(0.86, 0.38, 0.29), opacity: light.dawn,
            outlines: SetupRoomLean(
                center: Point(0.62 - 0.12 * light.dawn, 0.17), slant: 0.48, squash: 1
            ).outlines(Shape.panes)
        )
        return (bare + [sunlight] + shadow + [dimmed, moonlight, dawn]
            + lamp(HorizonRGB(0.44, 0.47, 0.92), strength: 0.62 * light.lamp, light: light))
            .filter { $0.opacity > 0 }
    }

    /// The light of the Mac's screen, in steps round it.
    static func lamp(_ color: HorizonRGB, strength: Double, light: SetupRoomLight)
        -> [SetupRoomLayer] {
        guard strength > 0 else { return [] }
        return (1 ... 6).map { step in
            let level = Double(step) / 6
            let below = Double(step - 1) / 6 * strength
            let spread = (1 - level.squareRoot()) * 0.62 * (1 - light.locked)
            return layer(
                color, (level * strength - below) / (1 - below),
                Shape.box(screenCenter, screenHalf + spread, radius: screenRadius + spread)
            )
        }
    }

    static func tabletop(_ light: SetupRoomLight) -> [SetupRoomLayer] {
        let top = Shape.box(Point(0, table - 1), Point(3, 1))
        var rings = lamp(HorizonRGB(0.40, 0.42, 0.85), strength: 0.40 * light.lamp, light: light)
        for index in rings.indices {
            rings[index].clips = [[Shape.outline(top)]]
        }
        let reflection = layer(HorizonRGB(0.62, 0.66, 1), 0.30 * light.lamp, [
            Point(0.235 - 0.1955, table - 0.045), Point(0.235 + 0.1955, table - 0.045),
            Point(0.235 + 0.1875, table - 0.125), Point(0.235 - 0.1875, table - 0.125)
        ])
        let edge = layer(
            HorizonRGB(light.wood.red * 1.35, light.wood.green * 1.35, light.wood.blue * 1.35), 1,
            Shape.box(Point(0, table - 0.003), Point(3, 0.003))
        )
        return [layer(light.wood, 1, top)] + rings + [reflection, edge]
    }

    static func mug(_ light: SetupRoomLight) -> [SetupRoomLayer] {
        let foot = Point(-0.075, table - 0.004)
        let body = Shape.box(foot + Point(0, 0.030), Point(0.028, 0.034), radius: 0.009)
        let color = light.mug
        var lit = layer(
            color.mixed(with: HorizonRGB(0.52, 0.55, 0.95), 0.75 * light.lamp), 1, body
        )
        lit.clips = [[Shape.outline(Shape.box(foot + Point(0.064, 0.030), Point(0.05, 0.05)))]]
        return [
            layer(
                HorizonRGB(color.red * 0.82, color.green * 0.82, color.blue * 0.82),
                1,
                Shape.handle.map { $0 + foot }
            ),
            layer(color, 1, body),
            lit
        ]
    }

    static func mac(_ light: SetupRoomLight) -> [SetupRoomLayer] {
        func shade(_ factor: Double) -> HorizonRGB {
            HorizonRGB(
                light.metal.red * factor, light.metal.green * factor, light.metal.blue * factor
            )
        }
        func lid(_ border: Double) -> [Point] {
            Shape.box(screenCenter, screenHalf + border, radius: screenRadius + border)
        }
        return [
            layer(
                HorizonRGB(0.02, 0.02, 0.06),
                0.45,
                Shape.box(Point(0.235, table - 0.030), Point(0.262, 0.006), radius: 0.005)
            ),
            layer(
                light.metal,
                1,
                Shape.box(Point(0.235, table - 0.013), Point(0.262, 0.010), radius: 0.007)
            ),
            layer(
                shade(0.66),
                1,
                Shape.box(Point(0.235, table - 0.006), Point(0.040, 0.004), radius: 0.003)
            ),
            layer(shade(0.8), 1, lid(0.0117)),
            layer(HorizonRGB(0.032, 0.032, 0.075), 1, lid(0.0093))
        ]
    }
}

/// The light in the room at one moment, and the colours it gives things.
struct SetupRoomLight {
    let time: Double
    /// From the last sun, through evening and night, to the first of dawn.
    let evening: Double
    let night: Double
    let nightfall: Double
    let dawn: Double
    /// How far the Mac's own light has been drawn back into its screen.
    let locked: Double
    private let drift: Double

    init(_ time: Double) {
        func ease(_ from: Double, _ until: Double, _ time: Double) -> Double {
            SetupOpening.smoothstep(from, until, time)
        }
        self.time = time
        self.drift = ease(0, 5, time)
        self.evening = ease(0.9, 3.9, time)
        self.night = ease(2.6, 5.6, time)
        self.nightfall = ease(3.4, 5.8, time)
        self.dawn = ease(7.2, 9.6, time)
        self.locked = ease(SetupOpening.locks, SetupOpening.locks + 0.4, time)
    }

    private func through(_ day: HorizonRGB, _ dusk: HorizonRGB, _ dark: HorizonRGB) -> HorizonRGB {
        day.mixed(with: dusk, evening).mixed(with: dark, nightfall)
    }

    var wall: HorizonRGB {
        through(
            HorizonRGB(0.80, 0.55, 0.44), HorizonRGB(0.40, 0.19, 0.33),
            HorizonRGB(0.062, 0.062, 0.180)
        ).mixed(with: HorizonRGB(0.17, 0.10, 0.27), dawn * 0.75)
    }

    var wood: HorizonRGB {
        through(
            HorizonRGB(0.47, 0.21, 0.16), HorizonRGB(0.20, 0.085, 0.16),
            HorizonRGB(0.030, 0.030, 0.095)
        ).mixed(with: HorizonRGB(0.085, 0.05, 0.14), dawn * 0.7)
    }

    var mug: HorizonRGB {
        through(
            HorizonRGB(0.93, 0.88, 0.80), HorizonRGB(0.56, 0.38, 0.50),
            HorizonRGB(0.13, 0.125, 0.30)
        ).mixed(with: HorizonRGB(0.34, 0.23, 0.45), dawn * 0.9)
    }

    var metal: HorizonRGB {
        through(
            HorizonRGB(0.74, 0.70, 0.72), HorizonRGB(0.42, 0.34, 0.50),
            HorizonRGB(0.155, 0.155, 0.33)
        )
    }

    var sun: HorizonRGB {
        HorizonRGB(1, 0.93, 0.76)
            .mixed(with: HorizonRGB(0.98, 0.52, 0.26), SetupOpening.smoothstep(0.2, 0.75, drift))
            .mixed(with: HorizonRGB(0.72, 0.25, 0.30), SetupOpening.smoothstep(0.72, 1, drift))
    }

    /// The window's light, sliding up the wall as the sun goes down.
    var sunLean: SetupRoomLean {
        SetupRoomLean(
            center: SetupRoomShape.Point(-0.40 + 0.50 * drift, -0.10 + 0.27 * drift),
            slant: 0.24 - 0.66 * drift, squash: 0.78 + 0.38 * drift
        )
    }

    var sunStrength: Double {
        (1 - SetupOpening.smoothstep(0.8, 1, drift)) * (1 - SetupOpening.smoothstep(4.6, 5.3, time))
    }

    var moon: Double {
        SetupOpening.smoothstep(5.9, 6.9, time) * (1 - 0.4 * dawn)
    }

    /// The Mac's light on the room.
    var lamp: Double {
        SetupOpening.smoothstep(1.6, 5.4, time) * (1 - locked)
    }
}
