import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    fputs("Usage: swift make_icon.swift output.png\n", stderr)
    exit(2)
}

let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()

let bounds = NSRect(origin: .zero, size: size)
let outer = NSBezierPath(roundedRect: bounds.insetBy(dx: 48, dy: 48), xRadius: 225, yRadius: 225)
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.18, alpha: 1),
    NSColor(calibratedRed: 0.02, green: 0.025, blue: 0.04, alpha: 1)
])!
gradient.draw(in: outer, angle: -55)

NSColor.white.withAlphaComponent(0.16).setStroke()
outer.lineWidth = 8
outer.stroke()

let glowRect = NSRect(x: 222, y: 222, width: 580, height: 580)
let glow = NSBezierPath(ovalIn: glowRect)
NSColor(calibratedRed: 0.48, green: 0.42, blue: 1, alpha: 0.14).setFill()
glow.fill()

let bubble = NSBezierPath(roundedRect: NSRect(x: 190, y: 274, width: 644, height: 466), xRadius: 120, yRadius: 120)
NSColor.white.withAlphaComponent(0.94).setFill()
bubble.fill()

let tail = NSBezierPath()
tail.move(to: NSPoint(x: 300, y: 300))
tail.line(to: NSPoint(x: 254, y: 196))
tail.line(to: NSPoint(x: 402, y: 282))
tail.close()
tail.fill()

NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.15, alpha: 1).setFill()
for x in [318.0, 454.0, 590.0] {
    NSBezierPath(ovalIn: NSRect(x: x, y: 456, width: 72, height: 72)).fill()
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("Could not create icon\n", stderr)
    exit(1)
}

try png.write(to: URL(fileURLWithPath: arguments[1]))
