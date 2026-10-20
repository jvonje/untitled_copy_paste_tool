import AppKit

enum Icon {
    /// Clipboard outline, drawn as a template so it follows the menu bar's light/dark tint.
    static let menuBar: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let body = NSBezierPath(roundedRect: NSRect(x: 3.5, y: 1.5, width: 11, height: 13.5),
                                    xRadius: 1.5, yRadius: 1.5)
            body.lineWidth = 1.1
            body.stroke()
            NSBezierPath(roundedRect: NSRect(x: 6, y: 13, width: 6, height: 3.5), xRadius: 1, yRadius: 1).fill()
            for y in [9.5, 6.5, 3.5] as [CGFloat] {
                NSRect(x: 6, y: y, width: 6, height: 1).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
}
