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
| Accessibility | finding other apps' menu bar items, opening them (`AXPress`), flipping their switches in System Settings |
| Screen Recording | reading the icon pixels for drawers and change detection |

macOS ties these grants to the code signature; an ad-hoc build may be asked again after each rebuild.

## How it works

Grouped apps leave the menu bar completely – no gap, no `»` – because Stacker turns off their switch in
**System Settings → Control Center → Menu Bar → Allow in the Menu Bar** (driven through Accessibility; System Settings
starts in the background and is closed again if Stacker started it).

1. Items are found via `AXExtrasMenuBar`; icons are captured from one strip of the display and cut out of the bar
   background. The picture is taken while the icon is still in the bar, right before it is switched off.
2. A switched-off app keeps its item in the Accessibility tree, so the drawer opens its menu with `AXPress` without
   bringing the icon back. Right before an app is switched off, Stacker ⌘-drags its icon next to the group's icon, so the
   menu opens right under the group icon.
3. When a grouped app's icon changes, the group's icon keeps its own symbol and shows the changed app's icon as a small
   picture-in-picture inset with a blue dot. Clicking the group while it shows a changed
   icon opens that app's own menu directly; ⌥-click or the right-click menu opens the drawer.
4. Icons that change constantly (clocks, meters, animations) are ignored once they exceed a limit (default: more than 3
   changes a minute; Settings → Ignore icons that change too often), so the group icon doesn't flicker. Change detection
   compares a tolerant 64-bit picture hash, not exact pixels.
5. Drawer tiles show each app's own (sharp) icon by default. The real menu bar glyph can't be read from the app, only
   photographed from the bar (it is ~16 pt, so it looks soft when enlarged); Settings → Icons in the drawer switches
   to it. The group icon's picture-in-picture always uses the glyph when it has one.
6. Quitting Stacker (menu, ⌘Q, `kill`) switches everything it hid back on. Apps that were already off before Stacker
   touched them are left alone.

## Known limits (read before relying on it)

- **Verified on macOS 27 (notch MacBook):** discovery, icon capture, switching a grouped app off (icon vanishes, no `»`),
  opening a switched-off app's menu through `AXPress`, restore on quit (also via SIGTERM), group icon placement.
- **Not verified / weak spots:**
  - Pixel changes of a switched-off icon can't be seen. Stacker watches the text an app exposes (title/tooltip) and,
    optionally (Settings → Re-check hidden icons), switches icons back on for a few seconds to compare them.
  - The Control Center switch list is a private UI; a future macOS may change its layout and Stacker would stop hiding
    (apps then simply stay visible).
  - If Stacker is force-killed (`kill -9`) or crashes, hidden apps stay off until you start and quit it again or flip
    them in System Settings.
- Hiding relies on the app being listed in that System Settings pane; apps that aren't are left visible.
- Icons over very bright or busy wallpapers can fail extraction; the drawer falls back to the app icon.
