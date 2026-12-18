import SwiftUI
import ServiceManagement
import StackerCore

struct SettingsActions {
    var requestScreenRecording: () -> Void
    var requestAccessibility: () -> Void
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: GroupStore
    let actions: SettingsActions

    var body: some View {
        TabView(selection: $model.settingsTab) {
            GroupsTab(model: model, store: store)
                .tabItem { Label("Groups", systemImage: "square.stack.3d.up") }
                .tag(SettingsTab.groups)
            GeneralTab(model: model, actions: actions)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
            HelpView()
                .tabItem { Label("Help", systemImage: "questionmark.circle") }
                .tag(SettingsTab.help)
        }
        .frame(minWidth: 780, minHeight: 540)
    }
}

// MARK: - Groups

private struct GroupNode: Identifiable {
    let id: UUID
    let name: String
    let symbol: String
    let children: [GroupNode]?
}

private func nodes(_ tree: GroupTree, ids: [UUID]) -> [GroupNode] {
    ids.compactMap { id in
        guard let g = tree.group(id) else { return nil }
        let kids = nodes(tree, ids: tree.childGroups(of: id))
        return GroupNode(id: id, name: g.name, symbol: g.symbol, children: kids.isEmpty ? nil : kids)
    }
}

private struct GroupsTab: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: GroupStore
    @State private var selection: UUID?
    @State private var confirmDelete = false

    var body: some View {
        HSplitView {
            sidebar
                .frame(minWidth: 210, idealWidth: 230, maxWidth: 300)
                .frame(maxHeight: .infinity)
            detail
                .frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity)
        }
        // Without this the tab view lets the split view shrink to its content and parks it at the bottom.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { if selection == nil { selection = store.tree.topLevel.first?.id } }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(nodes(store.tree, ids: store.tree.topLevel.map(\.id)), children: \.children, selection: $selection) { node in
                Label(node.name, systemImage: node.symbol)
            }
            .listStyle(.sidebar)
            .frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 4) {
                Menu {
                    Button("New Group") { selection = create(in: nil) }
                    Button("New Subgroup in Selection") { selection = create(in: selection) }.disabled(selection == nil)
                } label: { Image(systemName: "plus") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 26)
                Button { confirmDelete = true } label: { Image(systemName: "minus") }
                    .buttonStyle(.borderless).disabled(selection == nil).frame(width: 26)
                Spacer()
            }
            .padding(6)
        }
        .confirmationDialog("Delete this group?", isPresented: $confirmDelete) {
            Button("Delete Group", role: .destructive) {
                if let id = selection { store.update { $0.deleteGroup(id) }; selection = nil }
            }
        } message: {
            Text("Apps inside return to the menu bar. Subgroups move up one level.")
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let id = selection, store.tree.group(id) != nil {
            GroupDetail(model: model, store: store, groupID: id)
                .id(id)
        } else {
            ContentUnavailableView {
                Label("No Group Selected", systemImage: "square.stack.3d.up")
            } description: {
                Text(store.tree.groups.isEmpty ? "Create a group, then add the menu bar apps you want tucked away." : "Pick a group on the left, or create a new one.")
            } actions: {
                Button("New Group") { selection = create(in: nil) }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func create(in parent: UUID?) -> UUID {
        var id = UUID()
        store.update { id = $0.createGroup(name: parent == nil ? "New Group" : "New Subgroup", in: parent) }
        return id
    }
}

private let symbolChoices = [
    "square.stack.3d.up.fill", "folder.fill", "tray.full.fill", "archivebox.fill", "bolt.fill", "star.fill",
    "heart.fill", "gamecontroller.fill", "message.fill", "briefcase.fill", "hammer.fill", "wrench.and.screwdriver.fill",
    "shield.fill", "network", "cloud.fill", "music.note", "camera.fill", "paintbrush.fill",
    "doc.fill", "terminal.fill", "globe", "lock.fill", "cpu", "antenna.radiowaves.left.and.right",
]

private struct GroupDetail: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: GroupStore
    let groupID: UUID
    @State private var showAdd = false

    private var tree: GroupTree { store.tree }
    private var group: ItemGroup { tree.group(groupID) ?? ItemGroup(name: "") }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: Binding(get: { group.name }, set: { v in store.update { $0.rename(groupID, to: v) } }))
                    LabeledContent("Icon") {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 4), count: 8), spacing: 4) {
                            ForEach(symbolChoices, id: \.self) { s in
                                Button { store.update { $0.setSymbol(groupID, to: s) } } label: {
                                    Image(systemName: s).frame(width: 28, height: 26)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(group.symbol == s ? Color.accentColor.opacity(0.25) : .clear))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Picker("Inside", selection: Binding<UUID?>(
                        get: { tree.parent(of: groupID) },
                        set: { v in store.update { _ = $0.move(group: groupID, into: v) } }
                    )) {
                        Text("Menu Bar (top level)").tag(UUID?.none)
                        ForEach(tree.groups.filter { $0.id != groupID && tree.canNest(groupID, in: $0.id) }) { g in
                            Text(g.name).tag(UUID?.some(g.id))
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(height: 250)

            HStack {
                Text("Contents").font(.headline)
                Spacer()
                Button("Add…") { showAdd = true }
                    .popover(isPresented: $showAdd, arrowEdge: .bottom) {
                        AddPicker(model: model, store: store, groupID: groupID)
                    }
            }
            .padding(.horizontal, 20).padding(.bottom, 6)

            List {
                if group.members.isEmpty {
                    Text("Empty. Use Add… to put menu bar apps or other groups in here.")
                        .foregroundStyle(.secondary)
                }
                ForEach(group.members, id: \.self) { member in
                    MemberRow(model: model, store: store, member: member)
                }
                .onMove { from, to in store.update { $0.moveMembers(in: groupID, from: from, to: to) } }
            }
            .listStyle(.inset)
        }
    }
}

private struct MemberRow: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: GroupStore
    let member: Member

    var body: some View {
        switch member {
        case .item(let key):
            let info = AppInfo.resolve(owner: key.owner)
            let live = model.discovered.first { $0.key == key }
            let muted = store.mutedItems.contains(key)
            HStack(spacing: 10) {
                Image(nsImage: info.icon).resizable().frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(live?.displayName ?? info.name)
                    if live == nil && !AppInfo.isRunning(owner: key.owner) { Text("Not running").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Button { store.setMuted(key, !muted) } label: {
                    Image(systemName: muted ? "bell.slash" : "bell")
                }
                .buttonStyle(.borderless)
                .help(muted ? "Icon changes don't flash the group" : "Icon changes flash the group")
                Button { store.update { $0.assign(key, to: nil) } } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless).help("Remove from group")
            }
        case .group(let gid):
            let g = store.tree.group(gid)
            HStack(spacing: 10) {
                Image(systemName: g?.symbol ?? "folder").frame(width: 26).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(g?.name ?? "Group")
                    Text("Subgroup · \(store.tree.allItems(in: gid).count) apps").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { store.update { _ = $0.move(group: gid, into: nil) } } label: { Image(systemName: "arrow.up.right.square") }
                    .buttonStyle(.borderless).help("Move to top level")
            }
        }
    }
}

private struct AddPicker: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: GroupStore
    let groupID: UUID

    var body: some View {
        let tree = store.tree
        let items = model.discovered.filter { tree.groupContaining($0.key) != groupID }
        let groups = tree.groups.filter { $0.id != groupID && tree.parent(of: $0.id) != groupID && tree.canNest($0.id, in: groupID) }
        List {
            Section("Menu Bar Apps") {
                if items.isEmpty { Text("No other menu bar apps found.").foregroundStyle(.secondary) }
                ForEach(items) { item in
                    let info = AppInfo.resolve(owner: item.key.owner)
                    HStack {
                        Image(nsImage: info.icon).resizable().frame(width: 20, height: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.displayName)
                            if let other = tree.groupContaining(item.key).flatMap(tree.group) {
                                Text("Currently in \(other.name)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Add") { store.update { $0.assign(item.key, to: groupID) } }
                    }
                }
            }
            if !groups.isEmpty {
                Section("Groups") {
                    ForEach(groups) { g in
                        HStack {
                            Image(systemName: g.symbol).frame(width: 20)
                            Text(g.name)
                            Spacer()
                            Button("Add") { store.update { _ = $0.move(group: g.id, into: groupID) } }
                        }
                    }
                }
            }
        }
        .frame(width: 340, height: 360)
    }
}

// MARK: - General

private struct GeneralTab: View {
    @ObservedObject var model: AppModel
    let actions: SettingsActions
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Permissions") {
                PermissionRow(
                    title: "Screen Recording",
                    detail: "Lets Stacker read menu bar icons so drawers can show them and notice changes.",
                    granted: model.permissions.screenRecording, action: actions.requestScreenRecording
                )
                PermissionRow(
                    title: "Accessibility",
                    detail: "Lets Stacker open hidden apps and switch their menu bar icons off and on in System Settings.",
                    granted: model.permissions.accessibility, action: actions.requestAccessibility
                )
            }
            Section("Behavior") {
                Picker("Show changed icon on the group", selection: $model.flashSeconds) {
                    Text("10 seconds").tag(10.0)
                    Text("30 seconds").tag(30.0)
                    Text("2 minutes").tag(120.0)
                    Text("Until I open the group").tag(0.0)
                }
                Picker("Icons in the drawer", selection: $model.drawerGlyphs) {
                    Text("App icon").tag(false)
                    Text("Menu bar glyph").tag(true)
                }
                Text("The app icon is sharp. The menu bar glyph is what the app really shows in the bar, but it is tiny and can only be read from a screenshot, so it looks soft when enlarged.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Ignore icons that change too often", selection: $model.noisyLimit) {
                    Text("Never ignore").tag(0)
                    Text("More than 2 changes a minute").tag(2)
                    Text("More than 3 changes a minute").tag(3)
                    Text("More than 5 changes a minute").tag(5)
                }
                Text("An app whose icon keeps changing (a clock, a meter, an animation) would make the group icon flicker. Past this limit its changes stop showing on the group until it calms down.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Re-check hidden icons", selection: $model.peekSeconds) {
                    Text("Never").tag(0.0)
                    Text("Every 5 minutes").tag(300.0)
                    Text("Every 15 minutes").tag(900.0)
                }
                Text("Switched-off icons aren't drawn anywhere. Stacker notices changes in the text an app exposes (title, tooltip). For pictures only, it can briefly switch the icons back on for a few seconds to compare them.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Open Stacker at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                    }
            }
            Section("Menu Bar") {
                Toggle("Show grouped apps in the menu bar again", isOn: $model.revealAll)
                Text("Stacker hides grouped apps by turning off their switch in System Settings → Control Center → Menu Bar → Allow in the Menu Bar, so they leave no gap and no » behind. Quitting Stacker, or taking an app out of its group, switches the icon back on. System Settings opens briefly in the background when this happens.")
                    .font(.caption).foregroundStyle(.secondary)
                if let banner = model.banner { Text(banner).font(.caption).foregroundStyle(.orange) }
            }
            Section {
                Button("Quit Stacker") { NSApp.terminate(nil) }
            }
        }
        .formStyle(.grouped)
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? .green : .orange).font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted { Button("Grant…", action: action) }
        }
    }
}
