#!/usr/bin/env swift
// Generates AppIcon.icns: a modern, flat (Fluent-style) app icon.
// A friendly front-view OV vehicle stands on a route line with station dots,
// on a flat coloured squircle. Hand-drawn with bezier paths (no SF Symbols),
// so it represents public transport in general rather than only the metro.
// Run: swift gen_icon.swift
import AppKit

let outIconset = "Pendel.iconset"
try? FileManager.default.createDirectory(atPath: outIconset, withIntermediateDirectories: true)

// MARK: Palette (sRGB, 0–255 for readability)
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}
let bgTop      = rgb(255, 255, 255)  // white background…
let bgBottom   = rgb(244, 246, 250)  // …with a barely-there cool tint for depth
let amber      = rgb(252, 193, 28)   // vehicle body
let slate      = rgb(38, 44, 56)     // windshield band + feet
let window     = rgb(170, 180, 226)  // glass
let windowDeep = rgb(126, 140, 210)  // inner glass panels
let green      = rgb(96, 200, 48)    // route-display LEDs
let cream      = rgb(248, 246, 235)  // headlights
let track      = rgb(206, 213, 226)  // route line + side station dots (visible on white)
let dotSide    = rgb(150, 162, 184)
let bgGradient = NSGradient(colors: [bgTop, bgBottom])!

// MARK: Path helpers
func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}
func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
}

func render(px: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let s = CGFloat(px)
    let inset = s * 0.09
    let R = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = R.width * 0.2237   // Apple squircle-ish corner ratio
    let squircle = NSBezierPath(roundedRect: R, xRadius: radius, yRadius: radius)

    // Background squircle with a soft drop shadow for depth.
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
    shadow.shadowBlurRadius = s * 0.03
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    shadow.set()
    bgGradient.draw(in: squircle, angle: -90)
    NSShadow().set()   // clear shadow before drawing content

    squircle.addClip()

    // MARK: Route line (the "rails" the vehicle stands on) + station dots
    let lineY = R.minY + R.height * 0.17
    let trackW = R.width * 0.62
    let trackH = R.height * 0.020
    track.setFill()
    rounded(R.midX - trackW / 2, lineY - trackH / 2, trackW, trackH, trackH / 2).fill()
    let dotR = R.width * 0.030
    for (dx, accent) in [(-trackW / 2, false), (0, true), (trackW / 2, false)] {
        (accent ? amber : dotSide).setFill()
        circle(R.midX + dx, lineY, accent ? dotR * 1.15 : dotR).fill()
    }

    // MARK: Vehicle (flat front view)
    let vW = R.width * 0.50
    let vH = R.height * 0.58
    let vX = R.midX - vW / 2
    let vY = lineY + R.height * 0.05          // body bottom sits just above the line
    let bodyR = vW * 0.20

    // Feet (drawn first so the body overlaps their tops).
    slate.setFill()
    let footW = vW * 0.13
    let footTop = vY + vH * 0.05
    for fx in [vX + vW * 0.19, vX + vW * 0.68] {
        rounded(fx, lineY - R.height * 0.02, footW, footTop - (lineY - R.height * 0.02), footW * 0.30).fill()
    }

    // Body.
    amber.setFill()
    rounded(vX, vY, vW, vH, bodyR).fill()

    // Windshield band near the top.
    let bandInsetX = vW * 0.09
    let bandW = vW - bandInsetX * 2
    let bandH = vH * 0.20
    let bandX = vX + bandInsetX
    let bandY = vY + vH - bandH - vW * 0.08
    slate.setFill()
    rounded(bandX, bandY, bandW, bandH, bandH * 0.30).fill()

    // Route-display LEDs in the band (one wide, one short).
    green.setFill()
    let ledH = bandH * 0.42
    let ledY = bandY + (bandH - ledH) / 2
    let ledX = bandX + bandW * 0.11
    let ledW1 = bandW * 0.40
    rounded(ledX, ledY, ledW1, ledH, ledH * 0.30).fill()
    let ledW2 = bandW * 0.22
    rounded(ledX + ledW1 + bandW * 0.09, ledY, ledW2, ledH, ledH * 0.30).fill()

    // Windows: two panes with an amber pillar between them.
    let winTop = bandY - vH * 0.05
    let winBottom = vY + vH * 0.30
    let winH = winTop - winBottom
    let winInsetX = vW * 0.10
    let pillar = vW * 0.06
    let paneW = (vW - winInsetX * 2 - pillar) / 2
    let paneR = paneW * 0.20
    for px in [vX + winInsetX, vX + winInsetX + paneW + pillar] {
        window.setFill()
        rounded(px, winBottom, paneW, winH, paneR).fill()
        // Inner glass panel for a touch of depth (like the reference).
        windowDeep.setFill()
        let ip = winH * 0.06
        rounded(px + ip, winBottom + ip, paneW - ip * 2, winH * 0.52, paneR * 0.7).fill()
    }

    // Headlights.
    cream.setFill()
    let hlR = vW * 0.085
    let hlY = vY + vH * 0.13
    circle(vX + vW * 0.26, hlY, hlR).fill()
    circle(vX + vW * 0.74, hlY, hlR).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

// (filename, pixel size)
let targets: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]

var cache: [Int: Data] = [:]
for (name, px) in targets {
    let data = cache[px] ?? render(px: px)
    cache[px] = data
    try! data.write(to: URL(fileURLWithPath: "\(outIconset)/\(name)"))
}
print("Wrote \(targets.count) PNGs to \(outIconset)")
