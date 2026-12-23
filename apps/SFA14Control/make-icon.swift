import AppKit

// Renders a crisp 1024x1024 macOS app icon for SFA14 Control.
let size = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let rect = NSRect(x: 80, y: 80, width: 864, height: 864)
let bgPath = NSBezierPath(roundedRect: rect, xRadius: 196, yRadius: 196)

// Deep slate-to-indigo gradient background
let bgGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.06, green: 0.09, blue: 0.16, alpha: 1.0),
    NSColor(calibratedRed: 0.10, green: 0.17, blue: 0.29, alpha: 1.0),
    NSColor(calibratedRed: 0.07, green: 0.24, blue: 0.36, alpha: 1.0),
])!
bgGrad.draw(in: bgPath, angle: 45)

// Subtle glowing border
NSColor(calibratedRed: 0.24, green: 0.78, blue: 0.96, alpha: 0.42).setStroke()
bgPath.lineWidth = 10
bgPath.stroke()

// Subtle radial highlight in top-left
NSGraphicsContext.saveGraphicsState()
bgPath.addClip()
let glow = NSGradient(colors: [
    NSColor(calibratedRed: 0.20, green: 0.82, blue: 0.98, alpha: 0.28),
    NSColor(calibratedRed: 0.20, green: 0.82, blue: 0.98, alpha: 0.0),
])!
glow.draw(fromCenter: NSPoint(x: 310, y: 740), radius: 20, toCenter: NSPoint(x: 310, y: 740), radius: 520, options: [])
NSGraphicsContext.restoreGraphicsState()

// Center sleek hardware ring (suggests chip / dial / control)
let ringRect = NSRect(x: 242, y: 242, width: 540, height: 540)
let ringPath = NSBezierPath(ovalIn: ringRect)
let ringGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.16, green: 0.84, blue: 0.98, alpha: 0.95),
    NSColor(calibratedRed: 0.15, green: 0.91, blue: 0.68, alpha: 0.95),
])!
NSGraphicsContext.saveGraphicsState()
ringPath.lineWidth = 28
let strokedRing = ringPath.cgPath.copy(strokingWithWidth: 28, lineCap: .round, lineJoin: .round, miterLimit: 10)
NSBezierPath(cgPath: strokedRing).addClip()
ringGrad.draw(in: ringRect.insetBy(dx: -30, dy: -30), angle: -35)
NSGraphicsContext.restoreGraphicsState()

// Three minimalist control sliders inside the ring
struct SliderSpec { let x: CGFloat; let knobY: CGFloat }
let specs: [SliderSpec] = [
    SliderSpec(x: 392, knobY: 430),
    SliderSpec(x: 512, knobY: 605),
    SliderSpec(x: 632, knobY: 485),
]
for s in specs {
    // Track
    let track = NSBezierPath(roundedRect: NSRect(x: s.x - 16, y: 342, width: 32, height: 340), xRadius: 16, yRadius: 16)
    NSColor(calibratedWhite: 1.0, alpha: 0.22).setFill()
    track.fill()

    // Active bottom fill
    let activeH = max(32, s.knobY - 342)
    let active = NSBezierPath(roundedRect: NSRect(x: s.x - 16, y: 342, width: 32, height: activeH), xRadius: 16, yRadius: 16)
    let activeGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.14, green: 0.86, blue: 0.98, alpha: 1.0),
        NSColor(calibratedRed: 0.22, green: 0.95, blue: 0.72, alpha: 1.0),
    ])!
    activeGrad.draw(in: active, angle: 90)

    // Knob
    let knobRect = NSRect(x: s.x - 38, y: s.knobY - 38, width: 76, height: 76)
    let knob = NSBezierPath(ovalIn: knobRect)
    NSColor.white.setFill()
    knob.fill()
    NSColor(calibratedRed: 0.08, green: 0.20, blue: 0.30, alpha: 0.25).setStroke()
    knob.lineWidth = 4
    knob.stroke()
}

// Small "X1E" badge pill at bottom
let badgeRect = NSRect(x: 392, y: 128, width: 240, height: 68)
let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: 34, yRadius: 34)
NSColor(calibratedWhite: 0.0, alpha: 0.35).setFill()
badgePath.fill()
NSColor(calibratedRed: 0.24, green: 0.88, blue: 0.92, alpha: 0.45).setStroke()
badgePath.lineWidth = 3
badgePath.stroke()

let para = NSMutableParagraphStyle()
para.alignment = .center
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 38, weight: .bold),
    .foregroundColor: NSColor(calibratedRed: 0.82, green: 0.97, blue: 1.0, alpha: 1.0),
    .paragraphStyle: para,
]
let label = NSString(string: "SFA14")
label.draw(in: NSRect(x: 392, y: 136, width: 240, height: 50), withAttributes: attrs)

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"
try png.write(to: URL(fileURLWithPath: outPath))
