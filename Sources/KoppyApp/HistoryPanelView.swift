import AppKit
import KoppyCore
import SwiftUI

private struct MistPalette {
    let surface: Color
    let row: Color
    let selected: Color
    let border: Color
    let text: Color
    let secondary: Color
    let accent: Color

    init(dark: Bool) {
        if dark {
            surface = Color(red: 0.105, green: 0.145, blue: 0.17)
            row = Color(red: 0.14, green: 0.19, blue: 0.22)
            selected = Color(red: 0.20, green: 0.30, blue: 0.39)
            border = Color(red: 0.30, green: 0.39, blue: 0.44)
            text = Color(red: 0.94, green: 0.97, blue: 0.98)
            secondary = Color(red: 0.70, green: 0.78, blue: 0.82)
            accent = Color(red: 0.57, green: 0.75, blue: 0.99)
        } else {
            surface = Color(red: 0.965, green: 0.978, blue: 0.985)
            row = Color.white.opacity(0.72)
            selected = Color(red: 0.87, green: 0.93, blue: 0.99)
            border = Color(red: 0.75, green: 0.82, blue: 0.86)
            text = Color(red: 0.13, green: 0.21, blue: 0.25)
            secondary = Color(red: 0.33, green: 0.42, blue: 0.47)
            accent = Color(red: 0.19, green: 0.36, blue: 0.57)
        }
    }
}

struct HistoryPanelView: View {
    @ObservedObject private var controller: KoppyController
    @ObservedObject private var store: HistoryStore
    @Environment(\.colorScheme) private var scheme

    init(controller: KoppyController) {
        self.controller = controller
        self.store = controller.store
    }

    private var palette: MistPalette { MistPalette(dark: scheme == .dark) }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let status = controller.statusText {
                statusBanner(status)
            }
            if controller.showingSettings {
                settings
            } else {
                if controller.isExpanded { searchAndFilters }
                else if controller.searchVisible { compactSearch }
                clipList
                footer
            }
        }
        .background(palette.surface)
        .foregroundStyle(palette.text)
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
            .stroke(palette.border, lineWidth: 1))
        .padding(6)
        .frame(minWidth: 290, minHeight: 260)
        .alert("Delete favorite?", isPresented: Binding(
            get: { controller.favoritePendingDeletion != nil },
            set: { if !$0 { controller.favoritePendingDeletion = nil } }
        )) {
            Button("Delete", role: .destructive) { controller.confirmDeleteFavorite() }
            Button("Cancel", role: .cancel) { controller.favoritePendingDeletion = nil }
        } message: {
            Text("This removes the saved clip and its favorite permanently.")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Koppy")
                .font(.system(size: 16, weight: .semibold))
            Text("\(store.clips.count)")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(palette.secondary)
            Spacer(minLength: 4)
            if controller.showingSettings {
                Button("History") { controller.showingSettings = false }
                    .accessibilityLabel("Back to history")
            } else if controller.isExpanded {
                Button("Collapse") { controller.collapse() }
                    .accessibilityLabel("Collapse to recent clips")
            } else {
                Button("Expand") { controller.expand() }
                    .accessibilityLabel("Expand to full history")
            }
            Button { controller.dismiss() } label: {
                Image(systemName: "xmark")
            }
            .help("Close Koppy")
            .accessibilityLabel("Close Koppy")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 11)
        .background(palette.row)
        .overlay(alignment: .bottom) { Rectangle().fill(palette.border).frame(height: 1) }
    }

    private func statusBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .foregroundStyle(palette.accent)
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let action = controller.statusAction {
                Button(action.title) { action.perform() }
                    .buttonStyle(.borderless)
            }
            Button { controller.statusText = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss status")
        }
        .padding(10)
        .background(palette.selected)
        .padding(.horizontal, 10)
        .padding(.top, 9)
    }

    private var compactSearch: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(palette.secondary)
            TextField("Search recent clips", text: $controller.searchText)
                .textFieldStyle(.plain)
                .accessibilityLabel("Search recent clips")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(palette.row)
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    private var searchAndFilters: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(palette.secondary)
                TextField("Search all clips", text: $controller.searchText)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Search all clips")
                if !controller.searchText.isEmpty {
                    Button { controller.searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(palette.row)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))

            HStack {
                Button { controller.toggleFavoritesOnly() } label: {
                    Label("Favorites", systemImage: controller.favoritesOnly ? "star.fill" : "star")
                }
                .buttonStyle(.bordered)
                .tint(controller.favoritesOnly ? palette.accent : palette.secondary)
                .accessibilityValue(controller.favoritesOnly ? "On" : "Off")
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Picker("Type", selection: $controller.kindFilter) {
                    Text("All types").tag("")
                    ForEach(ClipKind.allCases) { kind in
                        Text(kind.label).tag(kind.rawValue)
                    }
                }
                .labelsHidden()
                .accessibilityLabel("Filter by type")
                Picker("App", selection: $controller.sourceFilter) {
                    Text("All apps").tag("")
                    ForEach(controller.sourceApps, id: \.self) { app in
                        Text(app).tag(app)
                    }
                }
                .labelsHidden()
                .accessibilityLabel("Filter by source app")
                Spacer(minLength: 0)
                if !controller.searchText.isEmpty || !controller.kindFilter.isEmpty
                    || !controller.sourceFilter.isEmpty || controller.favoritesOnly {
                    Button("Reset") {
                        controller.searchText = ""
                        controller.kindFilter = ""
                        controller.sourceFilter = ""
                        controller.favoritesOnly = false
                    }
                    .buttonStyle(.borderless)
                }
            }
            .font(.system(size: 12))
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var clipList: some View {
        Group {
            if controller.visibleClips.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: controller.isExpanded ? "line.3.horizontal.decrease.circle" : "clipboard")
                        .font(.system(size: 29, weight: .light))
                        .foregroundStyle(palette.secondary)
                    Text(emptyTitle)
                        .font(.system(size: 14, weight: .semibold))
                    Text(emptyMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(controller.visibleClips) { clip in
                            clipRow(clip)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyTitle: String {
        if controller.favoritesOnly {
            return store.clips.contains(where: \.isFavorite) ? "No matching favorites" : "No favorites yet"
        }
        return controller.isExpanded && !store.clips.isEmpty ? "No matching clips" : "Your history starts here"
    }

    private var emptyMessage: String {
        if controller.favoritesOnly {
            return store.clips.contains(where: \.isFavorite)
                ? "Try a different search or reset the filters."
                : "Star a clip to save it here."
        }
        return controller.isExpanded && !store.clips.isEmpty
            ? "Try a different search or reset the filters."
            : "Copy something in another app, then open Koppy again."
    }

    private func clipRow(_ clip: ClipRecord) -> some View {
        let selected = controller.selectedClip?.id == clip.id
        return HStack(spacing: 0) {
            Button {
                controller.selectedClipID = clip.id
                controller.paste(clip)
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: symbol(for: clip))
                        .font(.system(size: 15))
                        .foregroundStyle(palette.accent)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(clip.isSensitive ? "Private item" : clip.sourceApp)
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(clip.createdAt, style: .relative)
                                .font(.system(size: 11))
                                .foregroundStyle(palette.secondary)
                                .lineLimit(1)
                        }
                        if clip.kind == .image && !clip.isSensitive,
                           let data = try? store.payload(for: clip),
                           let image = NSImage(data: data) {
                            HStack(spacing: 8) {
                                Image(nsImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 48, height: 34)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                Text(clip.preview)
                                    .lineLimit(1)
                            }
                        } else {
                            Text(clip.isSensitive ? "Preview hidden · copy without revealing" : clip.preview)
                                .lineLimit(controller.isExpanded ? 2 : 1)
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(palette.text)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Paste \(clip.isSensitive ? "private item" : clip.preview) from \(clip.sourceApp)")
            Button { controller.toggleFavorite(clip) } label: {
                Image(systemName: clip.isFavorite ? "star.fill" : "star")
                    .font(.system(size: 15))
                    .foregroundStyle(clip.isFavorite ? palette.accent : palette.secondary)
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 7)
            .help(clip.isFavorite ? "Remove from favorites" : "Add to favorites")
            .accessibilityLabel(clip.isFavorite ? "Remove from favorites" : "Add to favorites")
        }
        .background(selected ? palette.selected : palette.row)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .stroke(selected ? palette.accent.opacity(0.6) : .clear, lineWidth: 1))
        .contextMenu {
            Button("Copy only") { controller.copyOnly(clip) }
            if !clip.isSensitive {
                Button("Mark sensitive") { controller.markSensitive(clip) }
            }
            Button("Delete", role: .destructive) { controller.requestDelete(clip) }
        }
    }

    private func symbol(for clip: ClipRecord) -> String {
        if clip.isSensitive { return "lock.fill" }
        switch clip.kind {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .image: return "photo"
        case .files: return "doc.on.doc"
        }
    }

    private var footer: some View {
        HStack(spacing: 7) {
            if controller.isExpanded {
                if controller.confirmingClear {
                    Text("Clear recent history? Favorites stay saved.").font(.system(size: 11))
                    Spacer(minLength: 0)
                    Button("Cancel") { controller.confirmingClear = false }
                    Button("Clear recent", role: .destructive) { controller.clearHistory() }
                } else {
                    Text("\(store.clips.count) saved")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondary)
                    Spacer(minLength: 0)
                    Button("Capture") { controller.captureScreenshot() }
                    Button("Clear recent") { controller.confirmingClear = true }
                    Button("Settings") { controller.showingSettings = true }
                }
            } else {
                Text("\(controller.visibleClips.count) \(controller.favoritesOnly ? "favorites" : "recent")")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondary)
                Spacer(minLength: 0)
                Button { controller.toggleFavoritesOnly() } label: {
                    Label("Favorites", systemImage: controller.favoritesOnly ? "star.fill" : "star")
                }
                .foregroundStyle(controller.favoritesOnly ? palette.accent : palette.text)
                .accessibilityValue(controller.favoritesOnly ? "On" : "Off")
                Button("Copy only") {
                    if let clip = controller.selectedClip { controller.copyOnly(clip) }
                }
                .disabled(controller.selectedClip == nil)
            }
        }
        .font(.system(size: 11))
        .buttonStyle(.borderless)
        .padding(.horizontal, 15)
        .padding(.vertical, 10)
        .background(palette.row)
        .overlay(alignment: .top) { Rectangle().fill(palette.border).frame(height: 1) }
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Group {
                    Text("Preferences")
                        .font(.system(size: 18, weight: .semibold))
                    Toggle("Play sound when using a clip", isOn: $controller.soundEnabled)
                        .onChange(of: controller.soundEnabled) { _, _ in controller.saveSound() }
                    Toggle("Launch Koppy at login", isOn: Binding(
                        get: { controller.launchAtLogin },
                        set: { controller.setLaunchAtLogin($0) }
                    ))
                    Text("Koppy runs without a menu bar icon. Open it with the global shortcut or from Finder.")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondary)
                }
                Divider()
                VStack(alignment: .leading, spacing: 9) {
                    Text("Appearance").font(.system(size: 14, weight: .semibold))
                    Picker("Theme", selection: $controller.theme) {
                        ForEach(KoppyTheme.allCases) { Text($0.displayName).tag($0) }
                    }
                    Picker("Compact layout", selection: $controller.compactLayout) {
                        ForEach(ClipLayout.allCases) { Text($0.displayName).tag($0) }
                    }
                    Picker("Expanded layout", selection: $controller.expandedLayout) {
                        ForEach(ClipLayout.allCases) { Text($0.displayName).tag($0) }
                    }
                }
                .onChange(of: controller.theme) { _, _ in controller.saveAppearance() }
                .onChange(of: controller.compactLayout) { _, _ in controller.saveAppearance() }
                .onChange(of: controller.expandedLayout) { _, _ in controller.saveAppearance() }
                Divider()
                VStack(alignment: .leading, spacing: 9) {
                    Text("Global shortcut").font(.system(size: 14, weight: .semibold))
                    Picker("Key", selection: $controller.shortcutKeyCode) {
                        ForEach(0..<letterKeyCodes.count, id: \.self) { index in
                            Text(letterKeyCodes[index].0).tag(letterKeyCodes[index].1)
                        }
                    }
                    HStack {
                        Toggle("Control", isOn: $controller.shortcutControl)
                        Toggle("Option", isOn: $controller.shortcutOption)
                    }
                    HStack {
                        Toggle("Command", isOn: $controller.shortcutCommand)
                        Toggle("Shift", isOn: $controller.shortcutShift)
                    }
                    Button("Save shortcut") { controller.saveShortcut() }
                    Text("Choose at least two modifier keys. Some shortcuts are reserved by macOS or other apps.")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondary)
                }
                Divider()
                VStack(alignment: .leading, spacing: 9) {
                    Text("Sensitive source apps").font(.system(size: 14, weight: .semibold))
                    TextField("Bundle IDs, separated by commas", text: $controller.sensitiveApps)
                    Button("Save app list") { controller.saveSensitiveApps() }
                    Text("Matching clips are encrypted and shown without a preview. You can also mark any clip sensitive from its context menu. Unrecognized secrets may be saved as normal history.")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondary)
                }
                Divider()
                Button("Quit Koppy") { NSApp.terminate(nil) }
            }
            .font(.system(size: 12))
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
