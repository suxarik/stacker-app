# How Stacker works

macOS has no public API to move or hide another app's menu bar icon. Stacker combines a few supported and semi-supported
mechanisms. This page explains each and where it is fragile.

## 1. Finding the icons: Accessibility

Every app that owns a menu bar item exposes it in its Accessibility tree as `AXExtrasMenuBar` → `AXMenuBarItem`.
Stacker reads each item's frame, title, description and tooltip, and can press it with `AXPress` to open its menu.

On recent macOS versions individual status items are *not* windows (they don't appear in `CGWindowList` or
ScreenCaptureKit); the only window is one full-width "MenuBarAgent" strip. Accessibility is therefore the only way to
discover items.

An item pushed out of the bar by lack of space disappears from this tree. A *switched-off* item (see below) stays in it,
with a stale frame – which is also what lets Stacker open its menu.

## 2. Hiding: "Allow in the Menu Bar"

Earlier versions pushed icons behind a collapsible divider, but anything that doesn't fit ends up under macOS's own
`»` overflow button. Stacker now uses the per-app switch from System Settings (*Control Center → Menu Bar → Allow in the
Menu Bar*). A switched-off app has no icon at all.

`MenuBarVisibility` automates that pane through Accessibility: it starts System Settings in the background (`open -g -j`),
presses the *Menu Bar* sidebar entry, finds the row by app name, presses the switch, verifies the new value and quits
System Settings again if it started it.

Rules that keep it safe:

- Stacker only turns off switches that it was asked to, and remembers which ones it flipped (persisted). On quit, and
  when an app leaves its group, those are switched back on. Switches you set yourself are never touched.
- The remembered list is *verified* against System Settings at launch rather than trusted.
- Apps without a row (system items) are reported, not retried in a loop.
- Hiding waits until no Stacker popover is open and the last edit is a few seconds old.

## 3. Opening a hidden app's menu

`AXPress` on a switched-off item still opens its menu, positioned at the item's last location. To make that location the
group icon, Stacker ⌘-drags the icon beside the group icon (synthetic mouse events) right before switching the app off.

## 4. Pictures of icons

The real image lives in the other app's process, and macOS exposes no API to read it. Stacker takes one ScreenCaptureKit
capture of the menu bar strip and crops each item out by its Accessibility frame. The translucent bar is removed by
estimating the background from the crop's border and turning "distance from background" into alpha. Monochrome icons
become a pure alpha mask so they render in any appearance.

Guards against bad pictures:

- Only photograph a layout that held still since the previous check (icons slide around while the bar rearranges).
- Take one careful capture before an app is hidden.
- Skip switched-off apps (their frame is stale and may sit on top of another icon) and anything overlapping another item.
- Reject crops with ink on their left/right edge: thin slivers are a neighbour and are erased, a cut-off glyph discards the
  whole picture.

Drawer tiles use the app's real icon by default because the glyph is only ~16 pt; the glyph is used for the inset on the
group icon, where it is drawn at its real size.

## 5. Noticing changes

- **Pixels.** An 8×8 average hash of the extracted artwork; a change is more than a few differing bits.
- **Text.** A hash of the item's Accessibility title/description/help, used for switched-off apps.
- **Mass changes** (≥ 60 % of icons at once, e.g. a dark-mode switch) are swallowed.
- **Noisy apps** (more than N changes a minute) are muted until quiet for a minute (`ChangeRateLimiter`).
- Optionally, every few minutes Stacker switches hidden icons back on for a moment to compare their pictures.

## 6. The group icon

Each top-level group is an `NSStatusItem`. New items are given a preferred position next to Control Center (a new item
would otherwise land at the far left, where a crowded bar hides it); after that macOS remembers wherever you ⌘-drag it.
When a child changes, the image becomes the group's symbol plus an inset of the child's icon and a dot.

## What Stacker stores

- `~/Library/Application Support/Stacker/groups.json` – your groups.
- A few preferences in `UserDefaults` (timings, the list of switches it turned off).
- Nothing else. Pictures of icons live in memory only; there is no network code.
