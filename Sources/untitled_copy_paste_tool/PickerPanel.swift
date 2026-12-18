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
        // The pinned column appeared or disappeared: resize and recenter.
        pickerView.onResize = { [weak self] in
            guard let self else { return }
            self.place(on: self.screen ?? NSScreen.main)
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func show() {
        pickerView.reset()
        let mouse = NSEvent.mouseLocation
        place(on: NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)
        makeKeyAndOrderFront(nil)
    }

    private func place(on screen: NSScreen?) {
        let size = pickerView.frame.size
        guard let vf = screen?.visibleFrame else { setContentSize(size); return }
        setFrame(NSRect(x: (vf.midX - size.width / 2).rounded(),
                        y: (vf.minY + vf.height * 0.62 - size.height / 2).rounded(),
                        width: size.width, height: size.height), display: true)
    }

    func hide() { orderOut(nil) }

    // Click anywhere else → close.
    func windowDidResignKey(_ notification: Notification) { hide() }
}

/// Draws the whole list by hand: 9 rows per page, monochrome, thin borders.
/// History on the left; pinned items in a narrower column on the right (only when there are any).
final class PickerView: NSView {
    static let perPage = 9

    enum Column { case history, pinned }

    var onPick: ((ClipItem) -> Void)?
    var onClose: (() -> Void)?
    var onResize: (() -> Void)?

    private let store: ClipboardStore
    private var focus: Column = .history
    private var page: [Column: Int] = [.history: 0, .pinned: 0]
    private var selected: [Column: Int] = [.history: 0, .pinned: 0]
    /// Set by the first ⇧⌫; a second ⇧⌫ clears that column, any other key cancels.
    private var pendingClear: Column?

    private let mainW: CGFloat = 560
    /// Pinned column ≈ main / golden ratio: clearly secondary, still wide enough to read.
    private let pinnedW: CGFloat = 346
    private let headerH: CGFloat = 30
    private let rowH: CGFloat = 26
    private let footerH: CGFloat = 40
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
        super.init(frame: .zero)
        setFrameSize(desiredSize)
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var showsPinned: Bool { !store.pinned.isEmpty }
    private var desiredSize: NSSize {
        NSSize(width: mainW + (showsPinned ? pinnedW : 0),
               height: headerH + rowH * CGFloat(Self.perPage) + footerH)
    }

    private func items(_ c: Column) -> [ClipItem] { c == .history ? store.items : store.pinned }
    private func pageCount(_ c: Column) -> Int { max(1, (items(c).count + Self.perPage - 1) / Self.perPage) }
    private func rowsOnPage(_ c: Column) -> Int {
        max(0, min(Self.perPage, items(c).count - page[c]! * Self.perPage))
    }
    private func x(_ c: Column) -> CGFloat { c == .history ? 0 : mainW }
    private func width(_ c: Column) -> CGFloat { c == .history ? mainW : pinnedW }

    func reset() {
        pendingClear = nil
        focus = .history
        page = [.history: 0, .pinned: 0]
        selected = [.history: 0, .pinned: 0]
        setFrameSize(desiredSize)
        needsDisplay = true
    }

    /// Called after the pinned list changed: keeps selections valid and resizes if the column toggled.
    private func pinnedChanged() {
        for c in [Column.history, .pinned] { clamp(c) }
        if !showsPinned { focus = .history }
        if frame.size != desiredSize {
            setFrameSize(desiredSize)
            onResize?()
        }
        needsDisplay = true
    }

    private func clamp(_ c: Column) {
        page[c] = min(page[c]!, pageCount(c) - 1)
        selected[c] = max(0, min(selected[c]!, rowsOnPage(c) - 1))
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()

        drawColumn(.history, title: "clipboard", empty: "nothing copied yet")
        if showsPinned {
            drawColumn(.pinned, title: "pinned", empty: "")
            NSColor.black.setFill()
            NSRect(x: mainW, y: 0, width: 1, height: bounds.height - footerH).fill()
        }

        // Footer
        let fy = bounds.height - footerH
        hairline(y: fy)
        let lineH = (footerH - 4) / 2
        draw("↑↓ move   ←→ page   ⇧←→ column   1–9 / ⏎ paste   esc close",
             font: smallFont, color: .black,
             in: NSRect(x: pad, y: fy + 2, width: mainW - pad * 2, height: lineH))
        let line2 = pendingClear.map {
            "⇧del again to clear all \($0 == .history ? "history" : "pinned items") · any other key cancels"
        } ?? "⇧↑↓ / ⇧1–9 reorder   p pin/unpin   del remove   ⇧del clear column"
        draw(line2, font: pendingClear == nil ? smallFont : NSFont.monospacedSystemFont(ofSize: 10.5, weight: .bold),
             color: .black,
             in: NSRect(x: pad, y: fy + 2 + lineH, width: mainW - pad * 2, height: lineH))

        // Outer border
        NSColor.black.setStroke()
        let border = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 1
        border.stroke()
    }

    private func drawColumn(_ c: Column, title: String, empty: String) {
        let x0 = x(c), w = width(c)
        let list = items(c)
        let focused = c == focus

        draw(title, font: focused ? boldFont : font, color: .black,
             in: NSRect(x: x0 + pad, y: 0, width: 200, height: headerH))
        let right = list.isEmpty ? "" : "\(page[c]! + 1)/\(pageCount(c))"
        drawRight(right, font: font, in: NSRect(x: x0 + pad, y: 0, width: w - pad * 2, height: headerH))
        NSColor.black.setFill()
        NSRect(x: x0, y: headerH, width: w, height: 1).fill()

        if list.isEmpty {
            draw(empty, font: font, color: .black,
                 in: NSRect(x: x0 + pad, y: headerH + rowH, width: w - pad * 2, height: rowH))
            return
        }
        for row in 0..<rowsOnPage(c) {
            let item = list[page[c]! * Self.perPage + row]
            let y = headerH + CGFloat(row) * rowH
            let rect = NSRect(x: x0, y: y, width: w, height: rowH).insetBy(dx: 1, dy: 0)
            let isSel = row == selected[c]
            // Focused column: filled selection. Other column: outlined, so you can see where you'll return.
            if isSel && focused {
                NSColor.black.setFill()
                rect.fill()
            } else if isSel {
                NSColor.black.setStroke()
                let path = NSBezierPath(rect: rect.insetBy(dx: 1.5, dy: 1.5))
                path.lineWidth = 1
                path.stroke()
            }
            let color: NSColor = isSel && focused ? .white : .black
            draw("\(row + 1)", font: boldFont, color: color,
                 in: NSRect(x: x0 + pad, y: y, width: 20, height: rowH))
            draw(Self.preview(item.text), font: font, color: color,
                 in: NSRect(x: x0 + pad + 24, y: y, width: w - pad * 2 - 24, height: rowH))
        }
    }

    private func hairline(y: CGFloat) {
        NSColor.black.setFill()
        NSRect(x: 0, y: y, width: bounds.width, height: 1).fill()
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

    /// Number-row key codes for 1–9 (by position, so ⇧+digit works on any keyboard layout).
    private static let digitKeyCodes: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]

    override func keyDown(with event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        let isClear = shift && (event.keyCode == 51 || event.keyCode == 117)
        if !isClear && pendingClear != nil {
            pendingClear = nil // any other key cancels the pending clear
            needsDisplay = true
        }
        switch event.keyCode {
        case 53: onClose?()                                  // esc
        case 36, 76: pick(row: selected[focus]!)             // return, enter
        case 125, 126:                                       // ↓ ↑
            let delta = event.keyCode == 125 ? 1 : -1
            if shift { reorder(by: delta) } else { move(delta) }
        case 124, 123:                                       // → ←
            let delta = event.keyCode == 124 ? 1 : -1
            if shift { switchColumn(delta) } else { turnPage(delta) }
        case 51, 117:                                        // ⌫, ⌦
            if shift { clearFocused(isRepeat: event.isARepeat) } else { deleteSelected() }
        case let code where shift && Self.digitKeyCodes[code] != nil:
            reorder(toRow: Self.digitKeyCodes[code]! - 1)    // ⇧1–9
        default:
            if event.charactersIgnoringModifiers?.lowercased() == "p" {
                togglePin()
            } else if let c = event.charactersIgnoringModifiers?.first, let n = c.wholeNumberValue, (1...9).contains(n) {
                pick(row: n - 1)
            } else {
                super.keyDown(with: event)
            }
        }
    }

    private func move(_ delta: Int) {
        let count = items(focus).count
        guard count > 0 else { return }
        var global = page[focus]! * Self.perPage + selected[focus]! + delta
        global = (global + count) % count // wrap around
        page[focus] = global / Self.perPage
        selected[focus] = global % Self.perPage
        needsDisplay = true
    }

    /// ⇧→ focuses the pinned column, ⇧← the history.
    private func switchColumn(_ delta: Int) {
        let target: Column = delta > 0 ? .pinned : .history
        guard target != focus, target == .history || showsPinned else { return }
        focus = target
        needsDisplay = true
    }

    /// ←/→ turn pages and stop at the first/last page (holding the key won't wrap around).
    @discardableResult
    private func turnPage(_ delta: Int) -> Bool {
        let target = page[focus]! + delta
        guard target >= 0, target < pageCount(focus) else { return false }
        page[focus] = target
        clamp(focus)
        needsDisplay = true
        return true
    }

    private var selectedIndex: Int { page[focus]! * Self.perPage + selected[focus]! }

    private func pick(row: Int) {
        let index = page[focus]! * Self.perPage + row
        guard row < rowsOnPage(focus), items(focus).indices.contains(index) else { return }
        onPick?(items(focus)[index])
    }

    private func deleteSelected() {
        guard rowsOnPage(focus) > 0 else { return }
        if focus == .history {
            store.remove(at: selectedIndex)
            clamp(.history)
            needsDisplay = true
        } else {
            store.removePinned(at: selectedIndex)
            pinnedChanged() // last one gone → column closes
        }
    }

    /// ⇧⌫ asks for confirmation; a second ⇧⌫ empties the focused column.
    private func clearFocused(isRepeat: Bool) {
        guard !items(focus).isEmpty, !isRepeat else { return } // holding ⇧⌫ doesn't confirm
        guard pendingClear == focus else {
            pendingClear = focus
            needsDisplay = true
            return
        }
        pendingClear = nil
        if focus == .history {
            store.clear()
            page[.history] = 0
            clamp(.history)
            needsDisplay = true
        } else {
            store.clearPinned()
            pinnedChanged()
        }
    }

    /// ⇧↑/⇧↓ moves the selected item one place up/down (across pages, stopping at the ends).
    private func reorder(by delta: Int) {
        reorder(toGlobal: selectedIndex + delta)
    }

    /// ⇧1–9 moves the selected item to that row of the current page.
    private func reorder(toRow row: Int) {
        guard row < rowsOnPage(focus) else { return }
        reorder(toGlobal: page[focus]! * Self.perPage + row)
    }

    private func reorder(toGlobal target: Int) {
        let from = selectedIndex
        guard items(focus).indices.contains(from), items(focus).indices.contains(target), target != from else { return }
        store.move(from: from, to: target, inPinned: focus == .pinned)
        page[focus] = target / Self.perPage   // selection follows the item
        selected[focus] = target % Self.perPage
        needsDisplay = true
    }

    private func togglePin() {
        guard rowsOnPage(focus) > 0 else { return }
        if focus == .history { store.pin(at: selectedIndex) } else { store.unpin(at: selectedIndex) }
        pinnedChanged()
    }

    private func hit(_ point: NSPoint) -> (Column, Int)? {
        let p = convert(point, from: nil)
        let c: Column = p.x < mainW ? .history : .pinned
        if c == .pinned && !showsPinned { return nil }
        let r = Int((p.y - headerH) / rowH)
        return p.y >= headerH && r >= 0 && r < rowsOnPage(c) ? (c, r) : nil
    }

    override func mouseMoved(with event: NSEvent) {
        if let (c, r) = hit(event.locationInWindow), c != focus || r != selected[c] {
            focus = c
            selected[c] = r
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        if let (c, r) = hit(event.locationInWindow) {
            focus = c
            pick(row: r)
        }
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
