#!/usr/bin/env swift

import AppKit
import Foundation

// Usage: compare-extension-icons.swift GENERATED_DIR COMMITTED_DIR
// Exits nonzero when a generated icon drifts from the committed one.

guard CommandLine.arguments.count == 3 else {
    FileHandle.standardError
        .write(Data("usage: compare-extension-icons.swift GENERATED COMMITTED\n".utf8))
    exit(64)
}

let generatedDirectory = URL(fileURLWithPath: CommandLine.arguments[1])
let committedDirectory = URL(fileURLWithPath: CommandLine.arguments[2])

/// PNGs written by different SDKs can carry different pixel layouts, so both
/// sides are redrawn into one RGBA layout before their bytes are compared.
func pixels(_ url: URL, size: Int) -> [UInt8]? {
    guard let data = try? Data(contentsOf: url),
          let source = NSBitmapImageRep(data: data),
          source.pixelsWide == size, source.pixelsHigh == size,
          let canvas = NSBitmapImageRep(
              bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
              colorSpaceName: .deviceRGB, bytesPerRow: size * 4, bitsPerPixel: 32
          ),
          let context = NSGraphicsContext(bitmapImageRep: canvas)
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    source.draw(
        in: NSRect(x: 0, y: 0, width: size, height: size),
        from: .zero,
        operation: .copy,
        fraction: 1,
        respectFlipped: false,
        hints: nil
    )
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    guard let bytes = canvas.bitmapData else { return nil }
    return Array(UnsafeBufferPointer(start: bytes, count: size * size * 4))
}

var failed = false
for size in [16, 32, 48, 128] {
    let name = "icon-\(size).png"
    guard let generated = pixels(generatedDirectory.appendingPathComponent(name), size: size),
          let committed = pixels(committedDirectory.appendingPathComponent(name), size: size)
    else {
        print("\(name): missing, unreadable or not \(size)x\(size)")
        failed = true
        continue
    }
    var squaredDifference = 0.0
    for index in generated.indices {
        let difference = Double(generated[index]) - Double(committed[index])
        squaredDifference += difference * difference
    }
    let normalizedRMS = (squaredDifference / Double(generated.count)).squareRoot() / 255
    // AppKit rasterization differs slightly between supported macOS SDKs.
    // The committed icons differ by at most 0.75% on the macOS 27 SDK.
    if normalizedRMS >= 0.01 {
        print("\(name): differs from the app icon by \(normalizedRMS * 100)%")
        failed = true
    }
}

exit(failed ? 1 : 0)
