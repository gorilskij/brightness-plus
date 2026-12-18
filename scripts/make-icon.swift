// Draws the app icon and writes Resources/AppIcon.icns (plus Resources/AppIcon.png for the README).
// Run: swift scripts/make-icon.swift
import Cocoa

let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
}

// Standard macOS icon shape: an 824pt rounded square centred on the 1024pt canvas, with a soft shadow.
let plate = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: plate, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.3).cgColor)
rgb(0x1a1c3a).setFill(); shape.fill()
ctx.restoreGState()

// Background: dark at the bottom-left, bright at the top-right, the range the app adds at both ends.
ctx.saveGState()
shape.addClip()
NSGradient(colorsAndLocations: (rgb(0x14163a), 0.0), (rgb(0x5a2a6e), 0.38), (rgb(0xe8663c), 0.72), (rgb(0xffc247), 1.0))!
    .draw(from: NSPoint(x: plate.minX, y: plate.minY), to: NSPoint(x: plate.maxX, y: plate.maxY), options: [])
ctx.restoreGState()

// Glyph: the menu bar icon (plus with eight separate rays), same proportions, scaled up.
let c = NSPoint(x: size / 2, y: size / 2), k: CGFloat = 34   // points of the 18pt menu icon -> pixels here
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: NSColor.black.withAlphaComponent(0.28).cgColor)
NSColor.white.set()
let glyph = NSBezierPath()
glyph.lineCapStyle = .round
glyph.lineWidth = 2.0 * k
glyph.move(to: NSPoint(x: c.x - 3.0 * k, y: c.y)); glyph.line(to: NSPoint(x: c.x + 3.0 * k, y: c.y))
glyph.move(to: NSPoint(x: c.x, y: c.y - 3.0 * k)); glyph.line(to: NSPoint(x: c.x, y: c.y + 3.0 * k))
glyph.stroke()
let rays = NSBezierPath()
rays.lineCapStyle = .round
rays.lineWidth = 1.6 * k
for i in 0..<8 {
    let a = CGFloat(i) * .pi / 4
    rays.move(to: NSPoint(x: c.x + cos(a) * 6.2 * k, y: c.y + sin(a) * 6.2 * k))
    rays.line(to: NSPoint(x: c.x + cos(a) * 8.1 * k, y: c.y + sin(a) * 8.1 * k))
}
rays.stroke()
ctx.restoreGState()
NSGraphicsContext.current?.flushGraphics()

let fm = FileManager.default
let png = URL(fileURLWithPath: "Resources/AppIcon.png")
try rep.representation(using: .png, properties: [:])!.write(to: png)

let iconset = fm.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
func run(_ tool: String, _ args: [String]) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
    p.standardOutput = FileHandle.nullDevice; try! p.run(); p.waitUntilExit()
}
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
        run("/usr/bin/sips", ["-z", "\(base * scale)", "\(base * scale)", png.path, "--out", iconset.appendingPathComponent(name).path])
    }
}
run("/usr/bin/iconutil", ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"])
print("Wrote Resources/AppIcon.icns and Resources/AppIcon.png")
