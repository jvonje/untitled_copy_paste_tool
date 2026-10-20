import AppKit
import Carbon
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum Key {
        static let maxItems = "maxItems"
        static let persist = "persistHistory"
        static let loginItemInitialized = "loginItemInitialized"
    }

    private static let historySizes = [50, 100, 200, 500]

    private let defaults = UserDefaults.standard
    private var store: ClipboardStore!
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private lazy var panel: PickerPanel = makePanel()

    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let persistItem = NSMenuItem(title: "Keep History After Restart", action: #selector(togglePersist), keyEquivalent: "")
    private let accessItem = NSMenuItem(title: "Grant Accessibility (needed to paste)…", action: #selector(openAccessibility), keyEquivalent: "")
    private let sizeMenu = NSMenu()

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: [Key.maxItems: 200, Key.persist: true])

        store = ClipboardStore(maxItems: defaults.integer(forKey: Key.maxItems),
                               persist: defaults.bool(forKey: Key.persist))
        store.start()

        setUpStatusItem()
        hotKey = HotKey(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(cmdKey | shiftKey)) { [weak self] in
            MainActor.assumeIsolated { self?.togglePanel() }
        }

        // Turn on launch-at-login the first time the app runs; respect the user's choice afterwards.
        if !defaults.bool(forKey: Key.loginItemInitialized) {
            try? SMAppService.mainApp.register()
            defaults.set(true, forKey: Key.loginItemInitialized)
        }

        // Ask for Accessibility once up front so the first paste just works.
        if !AXIsProcessTrusted() { promptAccessibility() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.saveNowBlocking()
    }

    // MARK: Panel

    private func makePanel() -> PickerPanel {
        let p = PickerPanel(store: store)
        p.pickerView.onPick = { [weak self] item in self?.paste(item) }
        p.pickerView.onClose = { [weak self] in self?.panel.hide() }
        return p
    }

    @objc private func togglePanel() {
        if panel.isVisible { panel.hide() } else { panel.show() }
    }

    private func paste(_ item: ClipItem) {
        store.copy(item)
        panel.hide()
        guard AXIsProcessTrusted() else {
            openAccessibility() // item is on the clipboard; ⌘V manually works meanwhile
            return
        }
        // Give the previous app a moment to regain key focus, then send ⌘V.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            let src = CGEventSource(stateID: .hidSystemState)
            let vKey = CGKeyCode(kVK_ANSI_V)
            let down = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: true)
            let up = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: false)
            down?.flags = .maskCommand
            up?.flags = .maskCommand
            down?.post(tap: .cgAnnotatedSessionEventTap)
            up?.post(tap: .cgAnnotatedSessionEventTap)
        }
    }

    // MARK: Menu bar

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Icon.menuBar
        statusItem.button?.toolTip = "untitled_copy_paste_tool"

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        let open = NSMenuItem(title: "Open Clipboard History", action: #selector(togglePanel), keyEquivalent: "v")
        open.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(open)
        menu.addItem(.separator())

        menu.addItem(loginItem)
        menu.addItem(persistItem)

        for size in Self.historySizes {
            let item = NSMenuItem(title: "\(size) items", action: #selector(setHistorySize(_:)), keyEquivalent: "")
            item.tag = size
            item.target = self
            sizeMenu.addItem(item)
        }
        let sizeItem = NSMenuItem(title: "History Size", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)

        menu.addItem(NSMenuItem(title: "Clear History", action: #selector(clearHistory), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(accessItem)
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        for item in menu.items where item.action != nil && item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
        statusItem.menu = menu
    }

    /// Refresh checkmarks only when the menu is about to open.
    func menuNeedsUpdate(_ menu: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        persistItem.state = store.persist ? .on : .off
        accessItem.isHidden = AXIsProcessTrusted()
        for item in sizeMenu.items { item.state = item.tag == store.maxItems ? .on : .off }
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login item"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func togglePersist() {
        store.persist.toggle()
        defaults.set(store.persist, forKey: Key.persist)
    }

    @objc private func setHistorySize(_ sender: NSMenuItem) {
        store.maxItems = sender.tag
        defaults.set(sender.tag, forKey: Key.maxItems)
    }

    @objc private func clearHistory() { store.clear() }

    /// The system prompt only ever shows once per app, so the menu item goes straight to
    /// System Settings (the prompt call still adds the app to the list if it's missing).
    @objc private func openAccessibility() {
        promptAccessibility()
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    private func promptAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
}
