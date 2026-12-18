# Stacker

A menu bar drawer for macOS. Put other apps' menu bar icons into **groups**; each group gets one icon of its own in the
menu bar. Click it to see a native popover with the icons inside. Groups can contain other groups. When an icon inside a
group changes, the group's menu bar icon temporarily becomes that icon (with a blue dot) so you notice.

## Build & run

    Scripts/build_app.sh        # -> build/Stacker.app (ad-hoc signed; set SIGN_IDENTITY for a stable signature)
    open build/Stacker.app
    swift test                  # group-tree and change-detection tests

Debug helpers: `Stacker --dump-items`, `Stacker --dump-icons <dir>` (list items / write captured icon PNGs).

## Permissions

| Permission | Used for |
|---|---|
| Accessibility | finding other apps' menu bar items, opening them (`AXPress`), ⌘-drag arranging |
| Screen Recording | reading the icon pixels for drawers and change detection |

macOS ties these grants to the code signature; an ad-hoc build may be asked again after each rebuild.

## How it works

macOS has no API to move another app's menu bar icon, so Stacker uses the same trick as Hidden Bar / Ice:

1. A **divider** status item. Collapsing it (10 000 pt wide) pushes everything left of it off-screen.
2. Grouped apps are ⌘-dragged left of the divider (synthetic events), everything else stays right of it.
3. Items are found via `AXExtrasMenuBar`; icons are captured from one strip of the display and cut out of the bar background.
4. Opening a hidden icon: reveal → `AXPress` on the real item → hide again after the next click/keystroke.

If Stacker quits or crashes the divider disappears and every icon comes back.

## Known limits (read before relying on it)

- **Verified on a real macOS 27 menu bar:** item discovery, icon capture/extraction (7 of 9 icons clean on a busy wallpaper),
  window/UI build, ⌘-drag synthesis moves a status item. **Not verified end to end:** auto-arranging third-party items, the
  collapse/hide cycle, reveal-and-open. Treat those as experimental; setup mode ("Show all grouped icons") plus a manual
  ⌘-drag is the fallback.
- Hidden icons cannot be captured, so changes to them are detected through Accessibility text (title/tooltip) only;
  pixel-level change detection works while an icon is visible.
- A crowded menu bar (notch Macs) can push the divider off-screen; Stacker then refuses to collapse and says so.
- Icons over very bright or busy wallpapers can fail extraction; the drawer falls back to the app icon.
