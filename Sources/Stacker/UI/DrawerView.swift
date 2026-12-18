import SwiftUI
import StackerCore

struct DrawerView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: GroupStore
    @ObservedObject var nav: DrawerNav
    let actions: DrawerActions

    private let tileWidth: CGFloat = 72
    private let tileHeight: CGFloat = 76
    private let spacing: CGFloat = 8

    private var tree: GroupTree { store.tree }

    var body: some View {
        Group {
            if let id = nav.path.last, let group = tree.group(id) {
                VStack(alignment: .leading, spacing: 12) {
                    header(group)
                    grid(group)
                        .id(group.id)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97)), removal: .opacity))
                    ForEach(notes(for: group), id: \.self) { note in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text(note).foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(14)
                .frame(width: width(for: group))
            } else {
                Text("This group no longer exists").padding(24)
            }
        }
        .animation(.snappy(duration: 0.22), value: nav.path)
        .onChange(of: nav.path) { _, path in
            if path.count > 1, let last = path.last { actions.viewed(last) }
        }
    }

    // MARK: Pieces

    /// Warnings that matter for this group only: apps in it that can't be hidden, plus any general error.
    private func notes(for group: ItemGroup) -> [String] {
        var out: [String] = []
        let stuck = tree.allItems(in: group.id).map(\.owner).filter { model.noSwitch.contains($0) }
        let names = Array(Set(stuck)).map { AppInfo.resolve(owner: $0).name }.sorted()
        if !names.isEmpty {
            out.append("\(names.joined(separator: ", ")) can't be hidden (no switch in System Settings) and stays in the menu bar.")
        }
        let owners = Set(tree.allItems(in: group.id).map(\.owner))
        out += model.itemErrors.filter { owners.contains($0.key) }.sorted { $0.key < $1.key }.map(\.value)
        if let banner = model.banner { out.append(banner) }
        return out
    }

    private func header(_ group: ItemGroup) -> some View {
        HStack(spacing: 8) {
            if nav.path.count > 1 {
                Button { nav.pop() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Back")
            }
            Image(systemName: group.symbol).foregroundStyle(.secondary)
            Text(group.name).font(.headline).lineLimit(1)
            Spacer(minLength: 12)
            Button(action: actions.openSettings) {
                Image(systemName: "gearshape").foregroundStyle(.secondary)
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Group Settings")
        }
    }

    @ViewBuilder
    private func grid(_ group: ItemGroup) -> some View {
        if group.members.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "tray").font(.system(size: 26, weight: .light)).foregroundStyle(.tertiary)
                Text("Nothing here yet").font(.callout).foregroundStyle(.secondary)
                Button("Add Apps…", action: actions.openSettings).controlSize(.small)
            }
            .frame(maxWidth: .infinity, minHeight: 110)
        } else {
            let cols = columnCount(group)
            let rows = (group.members.count + cols - 1) / cols
            let gridHeight = CGFloat(rows) * tileHeight + CGFloat(rows - 1) * spacing
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(tileWidth), spacing: spacing), count: cols), spacing: spacing) {
                    ForEach(group.members, id: \.self) { member in
                        switch member {
                        case .item(let key): itemTile(key, in: group)
                        case .group(let gid): subgroupTile(gid)
                        }
                    }
                }
            }
            .frame(height: min(gridHeight, 3.5 * tileHeight + 3 * spacing))
        }
    }

    private func itemTile(_ key: ItemKey, in group: ItemGroup) -> some View {
        let live = model.discovered.first { $0.key == key }
        let info = AppInfo.resolve(owner: key.owner)
        let name = live?.displayName ?? info.name
        let muted = store.mutedItems.contains(key)
        return Tile(
            title: name,
            badge: model.unseen.contains(key),
            dimmed: live == nil && !AppInfo.isRunning(owner: key.owner),
            action: { actions.activate(key) }
        ) {
            IconImage(snapshot: model.snapshots[key], fallback: info.icon, maxSize: CGSize(width: 40, height: 26), preferGlyph: model.drawerGlyphs)
        }
        .contextMenu {
            Button("Open") { actions.activate(key) }
            Divider()
            Button(muted ? "Notify When Icon Changes" : "Don't Notify When Icon Changes") { store.setMuted(key, !muted) }
            Button("Remove from Group") { store.update { $0.assign(key, to: nil) } }
        }
    }

    private func subgroupTile(_ gid: UUID) -> some View {
        let sub = tree.group(gid)
        let preview = Array(tree.allItems(in: gid).prefix(4))
        return Tile(
            title: sub?.name ?? "Group",
            badge: model.hasUnseen(in: gid),
            dimmed: false,
            action: { nav.push(gid) }
        ) {
            if preview.isEmpty {
                Image(systemName: sub?.symbol ?? "square.stack.3d.up.fill")
                    .font(.system(size: 20)).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.fixed(20), spacing: 4), GridItem(.fixed(20), spacing: 4)], spacing: 4) {
                    ForEach(preview, id: \.self) { key in
                        IconImage(snapshot: model.snapshots[key], fallback: AppInfo.resolve(owner: key.owner).icon,
                                  maxSize: CGSize(width: 20, height: 14), preferGlyph: model.drawerGlyphs)
                            .frame(width: 20, height: 14)
                    }
                }
            }
        }
        .contextMenu {
            Button("Open") { nav.push(gid) }
            Button("Move Out of This Group") { store.update { $0.move(group: gid, into: nil) } }
        }
    }

    private func columnCount(_ group: ItemGroup) -> Int { min(max(group.members.count, 1), 4) }

    private func width(for group: ItemGroup) -> CGFloat {
        let cols = CGFloat(group.members.isEmpty ? 3 : columnCount(group))
        return max(236, cols * tileWidth + (cols - 1) * spacing + 28)
    }
}

// MARK: - Building blocks

private struct Tile<Icon: View>: View {
    let title: String
    let badge: Bool
    let dimmed: Bool
    let action: () -> Void
    @ViewBuilder var icon: () -> Icon
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack { icon() }
                    .frame(width: 60, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(hovering ? 0.14 : 0.07))
                    )
                    .overlay(alignment: .topTrailing) {
                        if badge {
                            Circle().fill(Color.accentColor).frame(width: 9, height: 9)
                                .overlay(Circle().stroke(.background, lineWidth: 1.5))
                                .offset(x: 3, y: -3)
                        }
                    }
                Text(title)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: 72)
            }
            .opacity(dimmed ? 0.45 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .help(dimmed ? "\(title) isn't running" : title)
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A captured menu bar icon, or the app icon until the first capture succeeds.
struct IconImage: View {
    let snapshot: ItemSnapshot?
    let fallback: NSImage?
    let maxSize: CGSize
    /// Off (default): the app's own high-resolution icon. On: the captured menu bar glyph, which is only ~16 pt in the bar.
    var preferGlyph = false

    var body: some View {
        if preferGlyph, let snapshot {
            let s = fitted(snapshot.image.size, cap: 1.4)
            Image(nsImage: snapshot.image)
                .renderingMode(snapshot.isTemplate ? .template : .original)
                .resizable().interpolation(.high)
                .foregroundStyle(.primary)
                .frame(width: s.width, height: s.height)
        } else if let fallback {
            let s = fitted(CGSize(width: 40, height: 40), cap: 1)
            Image(nsImage: fallback).resizable().interpolation(.high).frame(width: s.width, height: s.height)
        } else {
            Image(systemName: "app.dashed").foregroundStyle(.secondary)
        }
    }

    private func fitted(_ native: CGSize, cap: CGFloat) -> CGSize {
        guard native.width > 0, native.height > 0 else { return maxSize }
        let k = min(maxSize.width / native.width, maxSize.height / native.height, cap)
        return CGSize(width: native.width * k, height: native.height * k)
    }
}
