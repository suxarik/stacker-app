# Stacker user guide

Stacker lives in the menu bar. It has no Dock icon and no main window; everything is in **Settings**
(right-click any Stacker icon → *Settings…*, or press ⌘, in the drawer).

## Contents

- [Groups](#groups)
- [The drawer](#the-drawer)
- [Change notifications](#change-notifications)
- [Settings reference](#settings-reference)
- [Hiding, showing and quitting](#hiding-showing-and-quitting)

## Groups

**Create a group.** Settings → Groups → **+** → *New Group*. Choose a name and an icon from the grid. The group appears
in the menu bar immediately; the icon follows your choices live.

**Add apps.** Select the group and press **Add…**. The list shows every app that currently has a menu bar item.
Press **Add** next to the ones you want. You can add several in a row; Stacker waits until you close the list and stop
editing (about four seconds) before it hides anything, so the list never closes under you.

**Remove apps.** Press the **⊖** next to an app in the group's contents. The app returns to the menu bar.

**Nest groups.** Choose a group and use **Inside** to move it into another group, or pick *New Subgroup in Selection* from
**+**. A subgroup is shown as a tile in its parent's drawer and opens in place; only top-level groups get a menu bar
icon.

**Delete a group.** Select it and press **−**. Apps inside return to the menu bar; subgroups move up one level.

## The drawer

Click a group's icon to open its drawer, a native popover.

- Click an app's tile to open **that app's menu**. It opens right under the group icon.
- Right-click a tile for *Open*, *Don't Notify When Icon Changes* and *Remove from Group*.
- Click a subgroup tile to open it; the **‹** button in the header goes back.
- The **gear** opens Settings.
- A small orange note appears when an app in the group can't be hidden (see below).

Right-click a group icon for *Open Drawer*, *Show Grouped Icons in Menu Bar*, *Settings…*, *Help…* and *Quit Stacker*.

## Change notifications

When a grouped app's icon changes, the group's menu bar icon keeps its own symbol and gets a small inset showing the
changed app's icon, plus a blue dot.

- **Click the group** while it shows an inset to open that app's menu immediately. **⌥-click** (or right-click →
  *Open Drawer*) opens the drawer instead.
- The inset fades after the time set in *Show changed icon on the group* (10 s, 30 s, 2 min, or until you open the group).
- The **bell** next to an app in Settings → Groups mutes its notifications.
- *Ignore icons that change too often* (default: more than 3 changes a minute) stops constantly changing icons from
  making the group icon flicker. It recovers once the app has been quiet for a minute.

What counts as a change: Stacker compares a coarse 64-bit picture of the icon (so wallpaper noise doesn't count) and
the text the app exposes to Accessibility (title and tooltip).

## Settings reference

### General

| Setting | Meaning |
|---|---|
| Permissions | Shows whether Accessibility and Screen Recording are granted; **Grant…** opens the right pane. |
| Show changed icon on the group | How long the inset stays. |
| Icons in the drawer | *App icon* (sharp, default) or *Menu bar glyph* (the real tiny icon, photographed; looks soft). |
| Ignore icons that change too often | Rate limit per app. |
| Re-check hidden icons | Never / every 5 / every 15 minutes: Stacker briefly switches hidden icons back on to compare their pictures. |
| Open Stacker at login | Starts Stacker when you log in. |
| Show grouped apps in the menu bar again | A setup switch that brings every grouped app back until you turn it off. |

### Help

The built-in manual, with a short version of this page.

## Hiding, showing and quitting

Stacker hides an app by turning off its switch in **System Settings → Control Center → Menu Bar → Allow in the Menu Bar**.
It drives that pane for you in the background; System Settings may flash briefly.

- **Ungroup an app / delete the group** → its switch is turned back on.
- **Quit Stacker** (menu, ⌘Q, or `kill`) → everything Stacker hid is switched back on.
- **Show grouped apps in the menu bar again** → the same, without quitting.
- Apps you had switched off yourself before grouping them are left alone when Stacker restores things.

Some menu bar items have no switch there – Siri, Spotlight, Wi-Fi, Control Center and a few other system items. Stacker
tells you in the drawer and leaves them where they are.

Before an app is switched off, Stacker moves its icon next to the group icon with a synthetic ⌘-drag (the cursor jumps
briefly). That is what makes the app's menu open under the group icon afterwards.
