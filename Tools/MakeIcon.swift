import AppKit

// Draws the dim app icon (warm amber squircle with a pink sparkle) as a 1024 px PNG.
// Usage: make-icon <output.png>

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// macOS icon grid: ~824 px rounded square centred in 1024.
let inset: CGFloat = 100
let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let shape = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)

// Soft drop shadow
NSGraphicsContext.saveGraphicsState()
let sh = NSShadow()
sh.shadowBlurRadius = 28
sh.shadowOffset = NSSize(width: 0, height: -10)
sh.shadowColor = NSColor(white: 0, alpha: 0.35)
sh.set()
NSColor.black.setFill()
shape.fill()
NSGraphicsContext.restoreGraphicsState()

// Warm gradient, like lamplight on a wall
NSGradient(colors: [
    NSColor(srgbRed: 0.93, green: 0.62, blue: 0.27, alpha: 1),
    NSColor(srgbRed: 0.55, green: 0.29, blue: 0.12, alpha: 1),
    NSColor(srgbRed: 0.20, green: 0.11, blue: 0.06, alpha: 1),
])!.draw(in: shape, angle: -70)

// Glow behind the sparkle
NSGraphicsContext.saveGraphicsState()
shape.addClip()
let glowRect = NSRect(x: size / 2 - 330, y: size / 2 - 300, width: 660, height: 660)
NSGradient(colors: [NSColor(srgbRed: 1, green: 0.85, blue: 0.95, alpha: 0.45),
                    NSColor(srgbRed: 1, green: 0.85, blue: 0.95, alpha: 0)])!
    .draw(in: NSBezierPath(ovalIn: glowRect), relativeCenterPosition: .zero)
NSGraphicsContext.restoreGraphicsState()

// Sparkle (SF Symbol), tinted pink
let pink = NSColor(srgbRed: 0.95, green: 0.83, blue: 0.93, alpha: 1)
let cfg = NSImage.SymbolConfiguration(pointSize: 420, weight: .regular)
    .applying(NSImage.SymbolConfiguration(paletteColors: [pink]))
if let sym = NSImage(systemSymbolName: "sparkle", accessibilityDescription: nil)?
    .withSymbolConfiguration(cfg) {
    let s = sym.size
    let r = NSRect(x: size / 2 - s.width / 2, y: size / 2 - s.height / 2 + 20, width: s.width, height: s.height)
    NSGraphicsContext.saveGraphicsState()
    let glow = NSShadow()
    glow.shadowBlurRadius = 40
    glow.shadowOffset = .zero
    glow.shadowColor = NSColor(srgbRed: 1, green: 0.8, blue: 0.95, alpha: 0.8)
    glow.set()
    sym.draw(in: r)
    NSGraphicsContext.restoreGraphicsState()
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
