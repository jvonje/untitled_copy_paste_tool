# untitled_copy_paste_tool

Tiny macOS clipboard history. Lives in the menu bar, opens with **⇧⌘V**.

| key | action |
| --- | --- |
| `1`–`9` | paste that item |
| `↑` `↓` | move selection (wraps across pages) |
| `←` `→` / scroll | previous / next page (stops at first / last page) |
| `⇧→` / `⇧←` | switch to the pinned column / back to the history |
| `⏎` | paste selected |
| `p` | pin selected / unpin (in the pinned column) |
| `⇧↑` `⇧↓` | move the selected item up / down |
| `⇧1`–`⇧9` | move the selected item to that row of the page |
| `⌫` | remove selected item (history or pinned) |
| `⇧⌫` `⇧⌫` | clear the whole focused column (history or pinned); press twice, any other key cancels |
| `esc` / click outside | close |

Menu bar icon → Launch at Login, Keep History After Restart, History Size (50/100/200/500), Clear History, Quit.

## Build & install

```bash
scripts/build.sh --install
```

Builds with plain `swiftc` (no Xcode or SwiftPM needed), signs, copies to `/Applications` and launches.
Launch at login is enabled on first run.

**Accessibility permission** is needed to send ⌘V into the previous app
(System Settings → Privacy & Security → Accessibility). Without it the item is still put on the clipboard.

**Stable signing (once per machine):**

```bash
scripts/make_cert.sh
```

Creates a self-signed code-signing certificate ("untitled_copy_paste_tool signing") in the login keychain;
`build.sh` uses it automatically. With it the Accessibility permission survives rebuilds. Without it the
build is signed ad-hoc, gets a new identity every time, and you need to remove and re-add the app in
the Accessibility list after each reinstall. To remove the certificate later, delete it in Keychain Access.

## Design notes

- AppKit only, no SwiftUI; the popup is one hand-drawn `NSView`. ~250 KB app, ~14 MB memory footprint idle.
- Clipboard is polled via `NSPasteboard.changeCount` every 0.5 s (with 0.3 s timer tolerance); contents are read only on change.
- Global hotkey uses Carbon `RegisterEventHotKey`: no event tap, no permission needed.
- Non-activating panel: focus never leaves the app you're typing in.
- Text only. Skips items > 256 KB and anything marked concealed/transient by password managers.
- History: `~/Library/Application Support/untitled_copy_paste_tool/history.json` (debounced writes).
- Pinned: `pinned.json` next to it, always saved; not trimmed by History Size or Clear History.
  Pinned items are only removed with `⌫` / `⇧⌫` in the pinned column.
  The pinned column (≈ 1/φ of the main width) only appears while something is pinned.
