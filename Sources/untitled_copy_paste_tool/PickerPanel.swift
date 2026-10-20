import AppKit

/// Borderless, non-activating panel: it takes keyboard focus without activating the app,
/// so the app you were typing in stays frontmost and receives the paste.
final class PickerPanel: NSPanel, NSWindowDelegate {
    let pickerView: PickerView

    init(store: ClipboardStore) {
        pickerView = PickerView(store: store)
        super.init(contentRect: NSRect(origin: .zero, size: pickerView.frame.size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        hasShadow = true
        backgroundColor = .white
        appearance = NSAppearance(named: .aqua)
        animationBehavior = .none
        contentView = pickerView
        delegate = self
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func show() {
        pickerView.reset()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            let size = frame.size
            setFrameOrigin(NSPoint(x: vf.midX - size.width / 2,
                                   y: vf.minY + vf.height * 0.62 - size.height / 2))
        }
        makeKeyAndOrderFront(nil)
    }

    func hide() { orderOut(nil) }

    // Click anywhere else → close.
    func windowDidResignKey(_ notification: Notification) { hide() }
}

/// Draws the whole list by hand: 9 rows per page, monochrome, thin borders.
final class PickerView: NSView {
    static let perPage = 9

    var onPick: ((ClipItem) -> Void)?
    var onClose: (() -> Void)?

    private let store: ClipboardStore
    private var page = 0
    private var selected = 0

    private let width: CGFloat = 560
    private let headerH: CGFloat = 30
    private let rowH: CGFloat = 26
    private let footerH: CGFloat = 26
    private let pad: CGFloat = 12

    private let font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    private let boldFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .semibold)
    private let smallFont = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
    private let truncating: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        return p
    }()

    init(store: ClipboardStore) {
        self.store = store
        let h = headerH + rowH * CGFloat(Self.perPage) + footerH
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: h))
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var pageCount: Int { max(1, (store.items.count + Self.perPage - 1) / Self.perPage) }
    private var rowsOnPage: Int { max(0, min(Self.perPage, store.items.count - page * Self.perPage)) }

    func reset() {
        page = 0
        selected = 0
        needsDisplay = true
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        NSColor.black.setFill()

        // Header
        draw("clipboard", font: boldFont, color: .black,
             in: NSRect(x: pad, y: 0, width: 200, height: headerH))
        let count = store.items.count
        let right = count == 0 ? "" : "\(page + 1)/\(pageCount)"
        drawRight(right, font: font, in: NSRect(x: pad, y: 0, width: width - pad * 2, height: headerH))
        hairline(y: headerH)

        // Rows
        if count == 0 {
            draw("nothing copied yet", font: font, color: .black,
                 in: NSRect(x: pad, y: headerH + rowH, width: width - pad * 2, height: rowH))
        } else {
            for row in 0..<rowsOnPage {
                let item = store.items[page * Self.perPage + row]
                let y = headerH + CGFloat(row) * rowH
                let rect = NSRect(x: 0, y: y, width: width, height: rowH)
                let isSel = row == selected
                if isSel {
                    NSColor.black.setFill()
                    rect.insetBy(dx: 1, dy: 0).fill()
                }
                let color: NSColor = isSel ? .white : .black
                draw("\(row + 1)", font: boldFont, color: color,
                     in: NSRect(x: pad, y: y, width: 20, height: rowH))
                draw(Self.preview(item.text), font: font, color: color,
                     in: NSRect(x: pad + 24, y: y, width: width - pad * 2 - 24, height: rowH))
            }
        }

        // Footer
        let fy = bounds.height - footerH
        hairline(y: fy)
        draw("↑↓ move   ←→ page   1–9 / ⏎ paste   del remove   esc close",
             font: smallFont, color: .black,
             in: NSRect(x: pad, y: fy, width: width - pad * 2, height: footerH))

        // Outer border
        NSColor.black.setStroke()
        let border = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 1
        border.stroke()
    }

    private func hairline(y: CGFloat) {
        NSColor.black.setFill()
        NSRect(x: 0, y: y, width: width, height: 1).fill()
    }

    private func draw(_ s: String, font: NSFont, color: NSColor, in rect: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color,
                                                     .paragraphStyle: truncating]
        let h = font.ascender - font.descender
        let r = NSRect(x: rect.minX, y: rect.minY + (rect.height - h) / 2, width: rect.width, height: h + 2)
        (s as NSString).draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                             attributes: attrs)
    }

    private func drawRight(_ s: String, font: NSFont, in rect: NSRect) {
        let w = (s as NSString).size(withAttributes: [.font: font]).width
        draw(s, font: font, color: .black, in: NSRect(x: rect.maxX - w, y: rect.minY, width: w + 1, height: rect.height))
    }

    /// One-line preview; only looks at the first few hundred characters.
    static func preview(_ text: String) -> String {
        var s = String(text.prefix(300))
        s = s.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: " ⏎ ")
            .replacingOccurrences(of: "\t", with: " ")
        return s.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Input

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onClose?()                                  // esc
        case 36, 76: pick(row: selected)                     // return, enter
        case 125: move(1)                                    // ↓
        case 126: move(-1)                                   // ↑
        case 124: turnPage(1)                                // →
        case 123: turnPage(-1)                               // ←
        case 51, 117: deleteSelected()                       // ⌫, ⌦
        default:
            if let c = event.charactersIgnoringModifiers?.first, let n = c.wholeNumberValue, (1...9).contains(n) {
                pick(row: n - 1)
            } else {
                super.keyDown(with: event)
            }
        }
    }

    private func move(_ delta: Int) {
        let count = store.items.count
        guard count > 0 else { return }
        var global = page * Self.perPage + selected + delta
        global = (global + count) % count // wrap around
        page = global / Self.perPage
        selected = global % Self.perPage
        needsDisplay = true
    }

    private func turnPage(_ delta: Int) {
        guard store.items.count > 0 else { return }
        page = (page + delta + pageCount) % pageCount
        selected = min(selected, rowsOnPage - 1)
        needsDisplay = true
    }

    private func pick(row: Int) {
        let index = page * Self.perPage + row
        guard row < rowsOnPage, store.items.indices.contains(index) else { return }
        onPick?(store.items[index])
    }

    private func deleteSelected() {
        guard rowsOnPage > 0 else { return }
        store.remove(at: page * Self.perPage + selected)
        if rowsOnPage == 0 && page > 0 { page -= 1 }
        selected = max(0, min(selected, rowsOnPage - 1))
        needsDisplay = true
    }

    private func row(at point: NSPoint) -> Int? {
        let p = convert(point, from: nil)
        let r = Int((p.y - headerH) / rowH)
        return p.y >= headerH && r >= 0 && r < rowsOnPage ? r : nil
    }

    override func mouseMoved(with event: NSEvent) {
        if let r = row(at: event.locationInWindow), r != selected {
            selected = r
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        if let r = row(at: event.locationInWindow) { pick(row: r) }
    }

    private var scrollAccum: CGFloat = 0

    override func scrollWheel(with event: NSEvent) {
        guard event.momentumPhase == [] else { return } // ignore inertia
        if event.phase == .began { scrollAccum = 0 }
        scrollAccum += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 10)
        if scrollAccum <= -40 { turnPage(1); scrollAccum = 0 }
        else if scrollAccum >= 40 { turnPage(-1); scrollAccum = 0 }
    }
}
