import CoreGraphics
import CurfewAtmosphere
import Foundation

/// A flat shape in setup's opening: one colour over the area its outlines
/// cover, inside every one of its clips.
struct SetupRoomLayer: Equatable {
    var color: HorizonRGB
    var opacity = 1.0
    var outlines: [[CGPoint]]
    /// The shape shows only where it is inside all of these.
    var clips: [[[CGPoint]]] = []
}

/// The outlines the room is built from, in the shader-like space the scene
/// was designed in: the origin at the middle of the window, y up, and one
/// unit per window height.
enum SetupRoomShape {
    typealias Point = SIMD2<Double>

    /// The window the scene is laid out in.
    static let design = CGSize(width: 920, height: 660)

    static func place(_ point: Point) -> CGPoint {
        CGPoint(
            x: design.width / 2 + design.height * point.x,
            y: design.height / 2 - design.height * point.y
        )
    }

    /// An outline in window points, always wound the same way so that shapes
    /// drawn together join instead of cancelling out.
    static func outline(_ points: [Point]) -> [CGPoint] {
        let next = points.dropFirst() + points.prefix(1)
        let area = zip(points, next).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }
        return (area < 0 ? points.reversed() : points).map { place($0) }
    }

    static func box(_ center: Point, _ half: Point, radius: Double = 0) -> [Point] {
        guard radius > 0.0001 else {
            return [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map {
                center + half * Point($0.0, $0.1)
            }
        }
        let radius = min(radius, half.x, half.y)
        let steps = min(24, max(4, Int(radius * 200)))
        return (0 ..< 4).flatMap { corner in
            let middle = center + (half - radius)
                * Point(corner == 0 || corner == 3 ? 1 : -1, corner < 2 ? 1 : -1)
            return (0 ... steps).map { step in
                let angle = (Double(corner) + Double(step) / Double(steps)) * .pi / 2
                return middle + radius * Point(cos(angle), sin(angle))
            }
        }
    }

    static func circle(radius: Double) -> [Point] {
        (0 ..< 96).map { step in
            let angle = Double(step) / 96 * 2 * .pi
            return radius * Point(cos(angle), sin(angle))
        }
    }

    /// The light of a window with two columns of three panes.
    static let panes: [[Point]] = [-0.17, 0.17].flatMap { across in
        [-0.27, 0, 0.27].map { box(Point(across, $0), Point(0.156, 0.121), radius: 0.003) }
    }

    /// The shadow of a plant in that light: three stems, each with nine leaves.
    static func plant(sway: Double) -> [[Point]] {
        (0 ..< 3).flatMap { stem -> [[Point]] in
            let foot = -0.38 + 0.16 * Double(stem)
            let curve = 0.13 * Double(stem) - 0.03
            let height = 0.36 + 0.16 * noise(stem + 2)
            func spine(_ height: Double) -> Point {
                Point(
                    foot + curve * height + 0.06 * height * height + 2 * sway * height,
                    height - 0.45
                )
            }
            let ups = (0 ... 12).map { height * Double($0) / 12 }
            let trunk = ups.map { spine($0) - Point(0.003, 0) }
                + ups.reversed().map { spine($0) + Point(0.003, 0) }
            let leaves = (0 ..< 9).map { index in
                let lift = 0.62 + 0.06 * Double(index) + 3 * sway
                return leaf(
                    at: spine(0.05 + height * Double(index) / 9),
                    angle: index.isMultiple(of: 2) ? lift : 3.24 - lift,
                    length: 0.140 - 0.007 * Double(index)
                )
            }
            return [trunk] + leaves
        }
    }

    private static func leaf(at base: Point, angle: Double, length: Double) -> [Point] {
        let along = Point(cos(angle), sin(angle))
        let across = Point(-along.y, along.x)
        func edge(_ step: Int, _ side: Double) -> Point {
            let place = Double(step) / 5 - 1
            return base + along * (length * Double(step) / 10)
                + across * (side * 0.022 * (1 - place * place))
        }
        return (0 ... 10).map { edge($0, 1) } + (1 ..< 10).reversed().map { edge($0, -1) }
    }

    /// The mug's handle: a band round the left of a circle.
    static let handle: [Point] = {
        func arc(_ radius: Double) -> [Point] {
            (0 ... 20).map { step in
                let angle = (0.30 + 1.40 * Double(step) / 20) * .pi
                return Point(-0.032 + radius * cos(angle), 0.034 + radius * sin(angle) / 0.92)
            }
        }
        return arc(0.0215) + arc(0.0125).reversed()
    }()

    /// A fixed, uneven value from 0 to 1 for each whole number.
    static func noise(_ index: Int) -> Double {
        let value = sin(Double(index) * 127.1) * 43758.5453
        return value - value.rounded(.down)
    }
}

/// How a window's light leans across the wall.
struct SetupRoomLean {
    var center: SetupRoomShape.Point
    var slant: Double
    var squash: Double

    func place(_ point: SetupRoomShape.Point) -> SetupRoomShape.Point {
        let rise = point.y / squash
        return center + SetupRoomShape.Point(point.x - rise * slant, rise)
    }

    func outlines(_ shapes: [[SetupRoomShape.Point]]) -> [[CGPoint]] {
        shapes.map { SetupRoomShape.outline($0.map(place)) }
    }
}
