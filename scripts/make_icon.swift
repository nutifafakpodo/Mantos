import AppKit

// Mantos icon: a storage drive being swept clean.
// Left: dust particles fading out along a sweep arc. Centre: the drive. Right: a clean sparkle.
let S = 1024.0
let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// Background squircle with a deep teal-to-blue gradient.
let bg = NSRect(x: 100, y: 100, width: 824, height: 824)
let bgPath = NSBezierPath(roundedRect: bg, xRadius: 185, yRadius: 185)
NSGradient(colors: [NSColor(red: 0.04, green: 0.55, blue: 0.62, alpha: 1),
                    NSColor(red: 0.10, green: 0.25, blue: 0.70, alpha: 1)])!.draw(in: bgPath, angle: -70)

// Soft highlight at the top.
NSGraphicsContext.saveGraphicsState()
bgPath.addClip()
NSGradient(colors: [NSColor(white: 1, alpha: 0.18), NSColor(white: 1, alpha: 0)])!
    .draw(in: NSRect(x: 100, y: 560, width: 824, height: 364), angle: -90)
NSGraphicsContext.restoreGraphicsState()

// The drive: a rounded slab with a light strip and status light.
let drive = NSRect(x: 250, y: 330, width: 524, height: 250)
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: NSColor(white: 0, alpha: 0.35).cgColor)
NSColor.white.setFill()
NSBezierPath(roundedRect: drive, xRadius: 56, yRadius: 56).fill()
ctx.setShadow(offset: .zero, blur: 0, color: nil)
// Face panel.
NSColor(red: 0.86, green: 0.93, blue: 0.97, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 290, y: 370, width: 444, height: 70), xRadius: 26, yRadius: 26).fill()
// Storage bar: mostly empty after a clean.
NSColor(red: 0.86, green: 0.90, blue: 0.95, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 300, y: 485, width: 424, height: 46), xRadius: 23, yRadius: 23).fill()
NSGradient(colors: [NSColor(red: 0.04, green: 0.65, blue: 0.70, alpha: 1),
                    NSColor(red: 0.15, green: 0.45, blue: 0.85, alpha: 1)])!
    .draw(in: NSBezierPath(roundedRect: NSRect(x: 300, y: 485, width: 150, height: 46), xRadius: 23, yRadius: 23), angle: 0)
// Status light (green = clean) and vents.
NSColor(red: 0.20, green: 0.85, blue: 0.55, alpha: 1).setFill()
NSBezierPath(ovalIn: NSRect(x: 650, y: 386, width: 38, height: 38)).fill()
NSColor(red: 0.55, green: 0.70, blue: 0.82, alpha: 1).setFill()
for i in 0..<4 {
    NSBezierPath(roundedRect: NSRect(x: 320 + Double(i) * 52, y: 392, width: 30, height: 26),
                 xRadius: 8, yRadius: 8).fill()
}

// Sweep arc across the top of the drive.
let arc = NSBezierPath()
arc.move(to: NSPoint(x: 200, y: 640))
arc.curve(to: NSPoint(x: 820, y: 690),
          controlPoint1: NSPoint(x: 380, y: 800), controlPoint2: NSPoint(x: 640, y: 800))
arc.lineWidth = 34
arc.lineCapStyle = .round
NSColor(white: 1, alpha: 0.9).setStroke()
arc.stroke()

// Dust being swept away: particles fading and shrinking to the left.
let dust: [(Double, Double, Double, Double)] = [
    (205, 700, 34, 0.75), (165, 610, 26, 0.55), (215, 545, 20, 0.40),
    (150, 520, 14, 0.28), (185, 760, 18, 0.35),
]
for (x, y, r, a) in dust {
    NSColor(white: 1, alpha: a).setFill()
    NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()
}

// Clean sparkle at the end of the sweep.
func sparkle(cx: Double, cy: Double, r: Double, color: NSColor) {
    let p = NSBezierPath()
    let k = r * 0.22
    p.move(to: NSPoint(x: cx, y: cy + r))
    p.curve(to: NSPoint(x: cx + r, y: cy), controlPoint1: NSPoint(x: cx + k, y: cy + k), controlPoint2: NSPoint(x: cx + k, y: cy + k))
    p.curve(to: NSPoint(x: cx, y: cy - r), controlPoint1: NSPoint(x: cx + k, y: cy - k), controlPoint2: NSPoint(x: cx + k, y: cy - k))
    p.curve(to: NSPoint(x: cx - r, y: cy), controlPoint1: NSPoint(x: cx - k, y: cy - k), controlPoint2: NSPoint(x: cx - k, y: cy - k))
    p.curve(to: NSPoint(x: cx, y: cy + r), controlPoint1: NSPoint(x: cx - k, y: cy + k), controlPoint2: NSPoint(x: cx - k, y: cy + k))
    color.setFill()
    p.fill()
}
let gold = NSColor(red: 1.0, green: 0.85, blue: 0.35, alpha: 1)
sparkle(cx: 790, cy: 790, r: 95, color: gold)
sparkle(cx: 690, cy: 850, r: 42, color: NSColor(white: 1, alpha: 0.95))

img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
