#!/usr/bin/swift
import AppKit
import Foundation

struct IconRendition {
    let filename: String
    let pixels: Int
}

let renditions = [
    IconRendition(filename: "icon_16x16.png", pixels: 16),
    IconRendition(filename: "icon_16x16@2x.png", pixels: 32),
    IconRendition(filename: "icon_32x32.png", pixels: 32),
    IconRendition(filename: "icon_32x32@2x.png", pixels: 64),
    IconRendition(filename: "icon_128x128.png", pixels: 128),
    IconRendition(filename: "icon_128x128@2x.png", pixels: 256),
    IconRendition(filename: "icon_256x256.png", pixels: 256),
    IconRendition(filename: "icon_256x256@2x.png", pixels: 512),
    IconRendition(filename: "icon_512x512.png", pixels: 512),
    IconRendition(filename: "icon_512x512@2x.png", pixels: 1024)
]

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: render-app-icon.swift <subject.svg> <appiconset-directory>\n", stderr)
    exit(2)
}

let subjectURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)

guard let subject = NSImage(contentsOf: subjectURL) else {
    fputs("Unable to load SVG subject: \(subjectURL.path)\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(
    at: outputURL,
    withIntermediateDirectories: true
)

func render(_ rendition: IconRendition) throws {
    let pixels = rendition.pixels
    guard
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixels,
            pixelsHigh: pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
    else {
        throw NSError(domain: "TuxBoxIcon", code: 1)
    }

    bitmap.size = NSSize(width: pixels, height: pixels)
    guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw NSError(domain: "TuxBoxIcon", code: 2)
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context

    let canvas = NSRect(x: 0, y: 0, width: pixels, height: pixels)
    NSColor(red: 0.36, green: 0.36, blue: 0.76, alpha: 1).setFill()
    canvas.fill()

    let background = NSGradient(
        colorsAndLocations: (NSColor(red: 0.43, green: 0.43, blue: 0.84, alpha: 1), 0),
        (NSColor(red: 0.34, green: 0.34, blue: 0.70, alpha: 1), 0.62),
        (NSColor(red: 0.29, green: 0.29, blue: 0.62, alpha: 1), 1)
    )
    background?.draw(in: canvas, angle: -90)

    let glowRect = canvas.insetBy(dx: -CGFloat(pixels) * 0.12, dy: -CGFloat(pixels) * 0.12)
        .offsetBy(dx: -CGFloat(pixels) * 0.18, dy: CGFloat(pixels) * 0.23)
    let glow = NSGradient(
        colorsAndLocations: (NSColor(red: 0.60, green: 0.58, blue: 1.0, alpha: 0.20), 0),
        (NSColor(red: 0.60, green: 0.58, blue: 1.0, alpha: 0), 1)
    )
    glow?.draw(in: NSBezierPath(ovalIn: glowRect), relativeCenterPosition: .zero)

    let subjectSide = CGFloat(pixels) * 0.56
    let subjectRect = NSRect(
        x: (CGFloat(pixels) - subjectSide) / 2,
        y: (CGFloat(pixels) - subjectSide) / 2 - CGFloat(pixels) * 0.01,
        width: subjectSide,
        height: subjectSide
    )

    let shadow = NSShadow()
    shadow.shadowColor = NSColor(red: 0.12, green: 0.10, blue: 0.38, alpha: 0.30)
    shadow.shadowBlurRadius = max(1, CGFloat(pixels) * 0.035)
    shadow.shadowOffset = NSSize(width: 0, height: -CGFloat(pixels) * 0.018)
    shadow.set()

    subject.draw(
        in: subjectRect,
        from: .zero,
        operation: .sourceOver,
        fraction: 1,
        respectFlipped: true,
        hints: [.interpolation: NSImageInterpolation.high]
    )

    NSGraphicsContext.restoreGraphicsState()

    guard
        let png = bitmap.representation(
            using: NSBitmapImageRep.FileType.png,
            properties: [:]
        )
    else {
        throw NSError(domain: "TuxBoxIcon", code: 3)
    }
    try png.write(to: outputURL.appendingPathComponent(rendition.filename))
}

do {
    for rendition in renditions {
        try render(rendition)
    }
} catch {
    fputs("Unable to render app icon: \(error)\n", stderr)
    exit(1)
}
