#!/usr/bin/env swift
//
// Generates the four full-bleed Curfew app-icon variants (dawn, day, dusk,
// night) as 1024×1024 opaque PNGs. CoreGraphics, no external tools — so the
// art fills the canvas edge-to-edge with zero transparency or stray plate
// colour (the bug that came from cropping margined Figma exports). macOS 26
// applies its own squircle mask, so we provide a square, opaque, full-bleed
// image and let the system round it.
//
// Usage: swift scripts/generate-app-icon.swift <out-dir>
//        → writes curfew-icon-{dawn,day,dusk,night}.png

import AppKit
import CoreGraphics
import Foundation

let canvasSize: CGFloat = 1024
let horizonY: CGFloat = 672 // horizon, from the top

struct RGB {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat

    init(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    var cgColor: CGColor {
        rgb(red, green, blue)
    }
}

struct Stop { let position: CGFloat; let color: RGB }

func rgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: red, green: green, blue: blue, alpha: alpha)
}

/// Flat & crisp: the upper sky is a flat field; the gradient only warms the band
/// near the horizon (a glow), then a solid sea and a flat sun. No halos, no
/// radial fills, no soft reflections.
struct Variant {
    let name: String
    let sky: [Stop] // top flat → horizon glow
    let sea: RGB
    let bodyY: CGFloat
    let bodyR: CGFloat
    let body: RGB
    let night: Bool
}

struct Star { let centerX: CGFloat; let centerY: CGFloat; let radius: CGFloat }

let variants: [Variant] = [
    Variant(
        name: "dawn",
        sky: [
            Stop(position: 0, color: RGB(0.17, 0.16, 0.31)),
            Stop(position: 0.52, color: RGB(0.17, 0.16, 0.31)),
            Stop(position: 1, color: RGB(0.85, 0.54, 0.40))
        ],
        sea: RGB(0.13, 0.09, 0.14),
        bodyY: 566,
        bodyR: 144,
        body: RGB(0.95, 0.66, 0.40),
        night: false
    ),
    Variant(
        name: "day",
        sky: [
            Stop(position: 0, color: RGB(0.24, 0.50, 0.74)),
            Stop(position: 0.55, color: RGB(0.24, 0.50, 0.74)),
            Stop(position: 1, color: RGB(0.73, 0.85, 0.93))
        ],
        sea: RGB(0.43, 0.63, 0.78),
        bodyY: 360,
        bodyR: 146,
        body: RGB(1.0, 0.84, 0.42),
        night: false
    ),
    Variant(
        name: "dusk",
        sky: [
            Stop(position: 0, color: RGB(0.09, 0.10, 0.19)),
            Stop(position: 0.5, color: RGB(0.09, 0.10, 0.19)),
            Stop(position: 1, color: RGB(0.78, 0.35, 0.21))
        ],
        sea: RGB(0.11, 0.07, 0.10),
        bodyY: 672,
        bodyR: 162,
        body: RGB(0.91, 0.45, 0.21),
        night: false
    ),
    Variant(
        name: "night",
        sky: [
            Stop(position: 0, color: RGB(0.05, 0.06, 0.13)),
            Stop(position: 0.62, color: RGB(0.05, 0.06, 0.13)),
            Stop(position: 1, color: RGB(0.11, 0.12, 0.23))
        ],
        sea: RGB(0.06, 0.07, 0.14),
        bodyY: 372,
        bodyR: 126,
        body: RGB(0.91, 0.93, 0.98),
        night: true
    )
]

let nightStars: [Star] = [
    Star(centerX: 305.0, centerY: 250.0, radius: 6.0),
    Star(centerX: 372.0, centerY: 165.0, radius: 4.0),
    Star(centerX: 700.0, centerY: 300.0, radius: 5.0),
    Star(centerX: 372.0, centerY: 690.0, radius: 4.0)
]

func gradient(_ stops: [Stop]) -> CGGradient {
    let space = CGColorSpaceCreateDeviceRGB()
    let colors = stops.map(\.color.cgColor) as CFArray
    let locs = stops.map(\.position)
    return CGGradient(colorsSpace: space, colors: colors, locations: locs)!
}

func makeOpaqueContext() -> CGContext {
    let space = CGColorSpaceCreateDeviceRGB()
    // Opaque context (noneSkipLast) — there is NO alpha channel, so corners
    // can never be transparent or a stray plate colour.
    let ctx = CGContext(
        data: nil,
        width: Int(canvasSize),
        height: Int(canvasSize),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    // Work top-down (match the design coordinates).
    ctx.translateBy(x: 0, y: canvasSize); ctx.scaleBy(x: 1, y: -1)
    return ctx
}

func drawSky(_ variant: Variant, in ctx: CGContext) {
    // Sky — fills the entire canvas.
    ctx.saveGState()
    ctx.addRect(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize)); ctx.clip()
    ctx.drawLinearGradient(
        gradient(variant.sky),
        start: CGPoint(x: 0, y: 0),
        end: CGPoint(x: 0, y: canvasSize),
        options: []
    )
    ctx.restoreGState()
}

func drawBodyDisc(_ variant: Variant, centerX: CGFloat, in ctx: CGContext) {
    ctx.setFillColor(variant.body.cgColor)
    ctx.fillEllipse(in: CGRect(
        x: centerX - variant.bodyR,
        y: variant.bodyY - variant.bodyR,
        width: variant.bodyR * 2,
        height: variant.bodyR * 2
    ))
}

func drawMoonAndStars(_ variant: Variant, centerX: CGFloat, in ctx: CGContext) {
    // Flat crescent: pale disc carved by a sky-coloured offset disc.
    drawBodyDisc(variant, centerX: centerX, in: ctx)
    ctx.setFillColor(variant.sky[0].color.cgColor)
    let off = variant.bodyR * 0.44
    let carveRadius = variant.bodyR * 0.94
    ctx.fillEllipse(in: CGRect(
        x: centerX - carveRadius + off,
        y: variant.bodyY - carveRadius - off * 0.45,
        width: carveRadius * 2,
        height: carveRadius * 2
    ))
    // A few crisp stars.
    ctx.setFillColor(rgb(0.90, 0.92, 0.98, 0.9))
    for star in nightStars {
        ctx.fillEllipse(in: CGRect(
            x: star.centerX - star.radius,
            y: star.centerY - star.radius,
            width: star.radius * 2,
            height: star.radius * 2
        ))
    }
}

func drawSeaAndHorizon(_ variant: Variant, in ctx: CGContext) {
    // Solid sea — a flat band that also occludes the lower half of a setting sun.
    ctx.setFillColor(variant.sea.cgColor)
    ctx.fill(CGRect(x: 0, y: horizonY, width: canvasSize, height: canvasSize - horizonY))

    // Crisp horizon line.
    ctx.setFillColor(rgb(1, 0.95, 0.9, variant.night ? 0.14 : 0.3))
    ctx.fill(CGRect(x: 0, y: horizonY - 1.5, width: canvasSize, height: 3))
}

func render(_ variant: Variant) -> CGImage {
    let ctx = makeOpaqueContext()
    drawSky(variant, in: ctx)

    let centerX = canvasSize / 2
    if variant.night {
        drawMoonAndStars(variant, centerX: centerX, in: ctx)
    } else {
        // Flat sun disc.
        drawBodyDisc(variant, centerX: centerX, in: ctx)
    }

    drawSeaAndHorizon(variant, in: ctx)
    return ctx.makeImage()!
}

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
for variant in variants {
    let img = render(variant)
    let rep = NSBitmapImageRep(cgImage: img)
    let data = rep.representation(using: .png, properties: [:])!
    let url = URL(fileURLWithPath: outDir).appendingPathComponent("curfew-icon-\(variant.name).png")
    do {
        try data.write(to: url)
    } catch {
        FileHandle.standardError.write(Data("failed to write \(url.path): \(error)\n".utf8))
        exit(1)
    }
    print("wrote \(url.lastPathComponent) (\(img.width)x\(img.height))")
}
