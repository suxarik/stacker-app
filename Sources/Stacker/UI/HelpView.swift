import SwiftUI

/// The in-app manual. Mirrors docs/USER_GUIDE.md in short form.
struct HelpView: View {
    private static let repo = URL(string: "https://github.com/suxarik/stacker-app")!

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                section("Getting started", "play.circle", [
                    "Open the **Groups** tab, press **+** and choose *New Group*. Pick a name and an icon.",
                    "Press **Add…** and choose the menu bar apps that should live in the group. They leave the menu bar right away.",
                    "Click the group's icon in the menu bar to open its drawer. Click an app in the drawer to open that app's menu.",
                ])
                section("Groups inside groups", "square.stack.3d.up", [
                    "Choose a group and use **Inside** to move it into another group, or *New Subgroup in Selection* from **+**.",
                    "Subgroups show up as tiles in their parent's drawer. Only top-level groups get a menu bar icon.",
                ])
                section("When an app's icon changes", "app.badge", [
                    "The group keeps its own icon, and the changed app appears as a small picture-in-picture inset with a blue dot.",
                    "Click the group while it shows an inset to open that app's menu straight away. **⌥-click** or right-click → *Open Drawer* opens the whole drawer instead.",
                    "The bell next to an app in the group mutes its changes. Apps that change constantly (clocks, meters) are ignored automatically; tune this under General → *Ignore icons that change too often*.",
                ])
                section("How apps get hidden", "eye.slash", [
                    "Stacker turns off the app's switch in **System Settings → Control Center → Menu Bar → Allow in the Menu Bar**. The icon disappears completely – no gap and no » button.",
                    "Stacker drives System Settings for you in the background. Don't be surprised if it flashes briefly after you add or remove an app.",
                    "Quitting Stacker switches everything it hid back on. *Show grouped apps in the menu bar again* (General, or the group's right-click menu) does it without quitting.",
                    "Some items – Siri, Spotlight, Control Center, Wi-Fi – have no such switch. Stacker tells you in the drawer and leaves them where they are.",
                ])
                section("Permissions", "lock.shield", [
                    "**Accessibility** lets Stacker find menu bar items, open their menus and flip the switches in System Settings.",
                    "**Screen Recording** lets Stacker take a tiny picture of an icon to notice changes. Nothing is stored or sent anywhere.",
                    "If a permission looks granted but Stacker says it isn't: remove Stacker from the list with **−**, add it again from /Applications, then quit and reopen Stacker.",
                ])
                section("Troubleshooting", "wrench.and.screwdriver", [
                    "**An app didn't hide.** Wait a few seconds after closing the Add popover – Stacker waits until you are done editing. Check that the app appears in System Settings → Menu Bar.",
                    "**An icon is missing after Stacker crashed.** Open System Settings → Control Center → Menu Bar and switch the app back on, or start Stacker and quit it normally.",
                    "**A group icon isn't visible.** On a crowded notch Mac the bar can be full. Group some apps first, or ⌘-drag the icon to the right.",
                    "**Drawer icons look soft.** Choose *App icon* under General → *Icons in the drawer*.",
                ])
                about
            }
            .padding(28)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSImage(named: "AppIcon") ?? NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text("Stacker").font(.title.bold())
                Text("Tuck menu bar icons into tidy drawers.").foregroundStyle(.secondary)
            }
        }
    }

    private func section(_ title: String, _ symbol: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.headline)
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").foregroundStyle(.secondary)
                    Text(LocalizedStringKey(line)).fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
            }
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider().padding(.bottom, 4)
            Text("Stacker \(version) · MIT License").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 14) {
                Link("Source & issues on GitHub", destination: Self.repo)
                Link("Full documentation", destination: Self.repo.appendingPathComponent("tree/main/docs"))
            }
            .font(.caption)
        }
    }
}
