<p align="center">
  <img src="docs/images/header.png" alt="Stacker – tuck your menu bar icons into tidy drawers" width="100%">
</p>

<p align="center">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue.svg"></a>
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-lightgrey.svg">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-orange.svg">
</p>

**Stacker** is a menu bar drawer for macOS. Put other apps' menu bar icons into **groups**: every group gets one icon of
its own, and the apps inside it disappear from the bar – completely, with no gap and no `»` overflow button. Click a
group to open a small native popover with everything inside. Groups can contain other groups.

When something inside a group changes its icon, the group's icon shows it as a small picture-in-picture inset with a
blue dot, so you still notice what matters without a bar full of icons.

> Built for crowded menu bars, especially notch MacBooks, where macOS silently drops icons it has no room for.

## Features

- **Real hiding.** Grouped apps are switched off in *System Settings → Control Center → Menu Bar → Allow in the Menu Bar*,
  so they vanish as if they were never there. Stacker switches them back on when you ungroup them or quit.
- **Drawers that look native.** A system popover with sharp app icons, subgroup tiles and a settings shortcut.
- **Groups of groups.** Nest as deep as you like; only top-level groups take space in the bar.
- **Change notifications.** The group keeps the icon you chose and shows the changed app as an inset. Click it to open
  that app's menu directly. Mute individual apps, and Stacker ignores icons that change constantly (clocks, meters).
- **Menus open where you expect.** A hidden app's menu drops down under the group icon, not at its old position.
- **Private by design.** No network access, no analytics. Pictures of icons are processed in memory and never stored.
- **Documented in the app.** Settings → Help has the whole manual.

## Install

Stacker is built from source for now (macOS 14 or later, Xcode 16+ / Swift 6 toolchain):

```sh
git clone https://github.com/suxarik/stacker-app.git
cd stacker-app
Scripts/build_app.sh               # -> build/Stacker.app
cp -R build/Stacker.app /Applications/
open /Applications/Stacker.app
```

On first launch Stacker asks for two permissions (Settings → General shows their state):

| Permission | Why |
|---|---|
| **Accessibility** | Find other apps' menu bar items, open their menus, flip their switches in System Settings. |
| **Screen Recording** | Take a tiny picture of an icon to notice when it changes. |

The build is ad-hoc signed with a stable identifier, so the permissions survive rebuilds. If macOS still shows them as
missing, remove Stacker from the list with **−**, add `/Applications/Stacker.app` again and relaunch.

## Quick start

1. Open **Settings → Groups**, press **+ → New Group**, pick a name and an icon.
2. **Add…** the menu bar apps you want tucked away. A few seconds after you close the picker, they leave the bar.
3. Click the group's icon to open the drawer; click an app to open its menu.

<p align="center">
  <img src="docs/images/settings-groups.png" alt="Stacker's Groups tab" width="48%">
  <img src="docs/images/settings-general.png" alt="Stacker's General tab" width="48%">
</p>

## Documentation

| | |
|---|---|
| [User guide](docs/USER_GUIDE.md) | Everything you can do, step by step |
| [How it works](docs/HOW_IT_WORKS.md) | The hiding trick, icon capture, change detection |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | Permissions, apps that won't hide, restoring icons |
| [Development](docs/DEVELOPMENT.md) | Layout, building, testing, debug switches |

## Known limits

- Developed and tested on **macOS 27** on a notch MacBook. Older versions should work but are untested.
- The *Allow in the Menu Bar* list is a private part of System Settings. A future macOS may change it; Stacker then
  simply stops hiding apps and leaves them visible.
- Items without a switch there (Siri, Spotlight, Wi-Fi, Control Center …) can't be hidden.
- A hidden icon can't be photographed, so a change that only alters the picture is seen only when you enable
  *Re-check hidden icons* (Stacker then switches icons back on for a few seconds). Changes to an app's title or tooltip
  are noticed without that.
- If Stacker is force-quit or crashes, hidden apps stay off until you start and quit it again (or flip their switches
  in System Settings).

## Contributing

Issues and pull requests are welcome. Run `swift test` before sending a change; see
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for the layout and the debug switches.

## License

[MIT](LICENSE) © 2026 suxarik
