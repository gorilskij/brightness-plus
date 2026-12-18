// Draws the README banner to docs/banner.png, in the style of the app icon.
// Run: swift scripts/make-banner.swift
import Cocoa

let W: CGFloat = 1600, H: CGFloat = 520
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
}
func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
}

// Plate: the icon's gradient, laid left to right so dark-to-bright follows the bar underneath.
let plate = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: W, height: H), xRadius: 56, yRadius: 56)
ctx.saveGState()
plate.addClip()
NSGradient(colorsAndLocations: (rgb(0x14163a), 0.0), (rgb(0x5a2a6e), 0.38), (rgb(0xe8663c), 0.74), (rgb(0xffc247), 1.0))!
    .draw(from: NSPoint(x: 0, y: 0), to: NSPoint(x: W, y: H * 0.55), options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
ctx.restoreGState()

ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 14, color: NSColor.black.withAlphaComponent(0.25).cgColor)

// Glyph: plus with eight separate rays, as in the app and menu bar icons.
let c = NSPoint(x: 205, y: 318), k: CGFloat = 11.5
NSColor.white.set()
let plus = NSBezierPath(); plus.lineCapStyle = .round; plus.lineWidth = 2.0 * k
plus.move(to: NSPoint(x: c.x - 3 * k, y: c.y)); plus.line(to: NSPoint(x: c.x + 3 * k, y: c.y))
plus.move(to: NSPoint(x: c.x, y: c.y - 3 * k)); plus.line(to: NSPoint(x: c.x, y: c.y + 3 * k))
plus.stroke()
let rays = NSBezierPath(); rays.lineCapStyle = .round; rays.lineWidth = 1.6 * k
for i in 0..<8 {
    let a = CGFloat(i) * .pi / 4
    rays.move(to: NSPoint(x: c.x + cos(a) * 6.2 * k, y: c.y + sin(a) * 6.2 * k))
    rays.line(to: NSPoint(x: c.x + cos(a) * 8.1 * k, y: c.y + sin(a) * 8.1 * k))
}
rays.stroke()

// Wordmark and tagline.
let title = NSAttributedString(string: "Brightness+", attributes: [.font: rounded(132, .bold), .foregroundColor: NSColor.white, .kern: -2.0])
title.draw(at: NSPoint(x: 340, y: 268))
let tagline = NSAttributedString(string: "The brightness keys, past both ends of the bar.",
                                 attributes: [.font: rounded(40, .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.9)])
tagline.draw(at: NSPoint(x: 346, y: 204))

// The extended bar: 6 dim, 16 normal, 8 boost segments with a tick at each switch-over.
let zones = [6, 16, 8], filled = 26
let segW: CGFloat = 38, gap: CGFloat = 5, tickSlot: CGFloat = 22, segH: CGFloat = 13
let total = CGFloat(zones.reduce(0, +)) * segW + CGFloat(zones.reduce(0, +) - 1) * gap + 2 * (tickSlot + gap)
var x = (W - total) / 2
let y: CGFloat = 92
var index = 0
for (z, count) in zones.enumerated() {
    if z > 0 {
        NSColor.white.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: NSRect(x: x + tickSlot / 2 - 2.5, y: y - 12, width: 5, height: segH + 24), xRadius: 2.5, yRadius: 2.5).fill()
        x += tickSlot + gap
    }
    for _ in 0..<count {
        (index < filled ? NSColor.white : NSColor.white.withAlphaComponent(0.28)).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: segW, height: segH), xRadius: 4, yRadius: 4).fill()
        x += segW + gap
        index += 1
    }
}
NSGraphicsContext.current?.flushGraphics()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "docs/banner.png"))
print("Wrote docs/banner.png")
