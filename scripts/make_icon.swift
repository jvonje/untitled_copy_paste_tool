// Renders the 1024×1024 app icon: white tile, thin black border, clipboard outline.
// Usage: swift scripts/make_icon.swift <out.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Tile (macOS icon grid: 824pt body inside 1024 canvas)
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSColor.white.setFill()
tile.fill()
NSColor.black.setStroke()
tile.lineWidth = 10
tile.stroke()

// Clipboard
NSColor.black.set()
let body = NSBezierPath(roundedRect: NSRect(x: 342, y: 262, width: 340, height: 440), xRadius: 34, yRadius: 34)
body.lineWidth = 26
body.stroke()
NSBezierPath(roundedRect: NSRect(x: 427, y: 670, width: 170, height: 84), xRadius: 22, yRadius: 22).fill()
for y in [560, 470, 380] as [CGFloat] {
    NSBezierPath(roundedRect: NSRect(x: 422, y: y, width: 180, height: 22), xRadius: 11, yRadius: 11).fill()
}

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
