# Troubleshooting

## Permissions look granted but Stacker says they aren't

macOS ties each grant to the app's code signature. A rebuilt or moved copy can look "granted" in System Settings while
the running app doesn't match it.

1. System Settings → Privacy & Security → **Accessibility** and **Screen & System Audio Recording**: select Stacker and
   remove it with **−**.
2. Add `/Applications/Stacker.app` again (**+**) and switch it on.
3. Quit Stacker from its menu and reopen it. Screen Recording often only takes effect after a relaunch.

Run Stacker from `/Applications` so there is exactly one copy. Two copies fight over the menu bar.

## An app didn't hide

- Wait a few seconds after closing the Add list – Stacker hides only when you've stopped editing.
- Open System Settings → Control Center → Menu Bar. The app must be in the *Allow in the Menu Bar* list. If it isn't
  (Siri, Spotlight, Wi-Fi …), Stacker can't hide it and says so in the drawer.
- The app must be running. Hidden apps that aren't running are handled when they start.
- Check Settings → General that both permissions are granted.

## An icon is missing from the menu bar

Stacker hides apps by switching them off in System Settings, so a missing icon is usually just that switch.

- Quit Stacker normally – it switches everything back on.
- Or open System Settings → Control Center → Menu Bar and turn the app on by hand.
- After a crash or `kill -9`, start Stacker once and quit it again, or use the switches directly.

If the bar is simply full (notch Macs), macOS drops the leftmost icons. Group a few apps, or quit some.

## The group icon isn't in the menu bar

On a very crowded bar the group icon itself can be pushed out. Hide a few apps first (they free space), or ⌘-drag the
icon to the right once it is visible. macOS remembers the position.

## The drawer's icons look soft or wrong

Settings → General → *Icons in the drawer* → **App icon** (the default) is always sharp. The *Menu bar glyph* option shows
a photograph of the real ~16 pt icon, which is soft when enlarged and can be wrong if the bar was rearranging.

## The group icon flickers

Some apps change their icon constantly. Lower the limit under *Ignore icons that change too often*, or mute that app with
the bell in Settings → Groups.

## A hidden app's menu opens in the wrong place

It opens where the icon last was. Stacker parks the icon next to the group icon when you add the app; apps that were
hidden by an older version, or whose switch you turned off yourself, keep their old position. Remove the app from the
group and add it again.

## Logs

When started from Terminal, Stacker logs to stderr:

```sh
/Applications/Stacker.app/Contents/MacOS/Stacker
```

Start it with `STACKER_ALLOW_MULTIPLE=1` if another copy is running.
