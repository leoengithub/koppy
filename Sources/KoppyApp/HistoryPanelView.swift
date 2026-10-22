import AppKit
import KoppyCore
import SwiftUI

/// Decoded image thumbnails, so scrolling a grid does not re-read payloads from disk.
@MainActor
private enum ThumbnailCache {
    static let images = NSCache<NSUUID, NSImage>()

    static func image(for clip: ClipRecord, store: HistoryStore) -> NSImage? {
        let key = clip.id as NSUUID
        if let cached = images.object(forKey: key) { return cached }
        guard let data = try? store.payload(for: clip), let image = NSImage(data: data) else { return nil }
        images.setObject(image, forKey: key)
        return image
    }
}

/// One evaluation of the controller's rows, shared by every part of a single render.
@MainActor
private struct Listing {
    let sections: [ClipSection]
    let numbers: [UUID: Int]
    let selected: ClipRecord?

    init(controller: KoppyController) {
        sections = controller.sections
        let flat = sections.flatMap(\.clips)
        numbers = Dictionary(uniqueKeysWithValues: flat.prefix(QuickPick.maxRows).enumerated().map { ($1.id, $0 + 1) })
        selected = flat.first(where: { $0.id == controller.selectedClipID }) ?? flat.first
    }

    var isEmpty: Bool { sections.isEmpty }
}

private struct IconButton: View {
    @Environment(\.koppyStyle) private var style
    @State private var hovering = false
    let symbol: String
    let label: String
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(active ? style.accent : style.secondary)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovering ? style.rowHover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct HistoryPanelView: View {
    @ObservedObject private var controller: KoppyController
    @ObservedObject private var store: HistoryStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var searchFocused: Bool
    @State private var hoveredID: UUID?

    init(controller: KoppyController) {
        self.controller = controller
        self.store = controller.store
    }

    private var style: KoppyStyle {
        KoppyStyle(theme: controller.theme, systemDark: scheme == .dark,
                   reduceTransparency: controller.reduceTransparency,
                   increaseContrast: controller.increaseContrast,
                   transparency: controller.transparency)
    }

    private var layout: ClipLayout { controller.activeLayout }

    var body: some View {
        let style = self.style
        let listing = Listing(controller: controller)
        let shape = RoundedRectangle(cornerRadius: style.panelRadius, style: .continuous)
        VStack(spacing: 0) {
            header(count: listing.sections.reduce(0) { $0 + $1.clips.count })
            if let status = controller.statusText {
                statusBanner(status)
            }
            if controller.showingSettings {
                settings
            } else {
                if controller.isExpanded {
                    searchAndFilters
                } else if controller.searchVisible {
                    searchField.padding(.horizontal, 12).padding(.vertical, 8)
                }
                clipList(listing)
                footer(listing)
            }
        }
        .background { PanelSurface(style: style) }
        .clipShape(shape)
        .overlay(shape.inset(by: 0.5).stroke(style.border, lineWidth: 0.5))
        .overlay(shape.strokeBorder(style.outline, lineWidth: 0.5))
        .environment(\.koppyStyle, style)
        .environment(\.colorScheme, style.isDark ? .dark : .light)
        .tint(style.accent)
        .foregroundStyle(style.text)
        .frame(minWidth: 290, minHeight: 260)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: controller.theme)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: controller.showKeyLabels)
        .onAppear { syncColumns() }
        .onChange(of: controller.activeLayout) { _, _ in syncColumns() }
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

    private func syncColumns() {
        controller.gridColumns = layout == .grid ? 2 : 1
    }

    // MARK: Header and banner

    private func header(count: Int) -> some View {
        HStack(spacing: 2) {
            if controller.showingSettings {
                IconButton(symbol: "chevron.left", label: "Back to history") {
                    controller.showingSettings = false
                }
                Text(style.terminal ? "settings" : "Settings")
                    .font(style.font(13, .semibold))
                    .foregroundStyle(style.terminal ? style.accent : style.text)
            } else if style.terminal {
                Text("koppy")
                    .font(style.font(13, .semibold))
                    .foregroundStyle(style.accent)
                    .padding(.leading, 6)
                Text(controller.isExpanded ? "all clips" : "\(count) recent")
                    .font(style.font(11))
                    .foregroundStyle(style.secondary)
                    .padding(.leading, 6)
            } else {
                Text("Koppy")
                    .font(style.font(13, .semibold))
                    .foregroundStyle(style.secondary)
                    .padding(.leading, 6)
            }
            Spacer(minLength: 4)
            if !controller.showingSettings {
                if !controller.isExpanded {
                    IconButton(symbol: controller.favoritesOnly ? "star.fill" : "star",
                               label: "Show favorites only", active: controller.favoritesOnly) {
                        controller.toggleFavoritesOnly()
                    }
                }
                if controller.isExpanded {
                    IconButton(symbol: "arrow.down.right.and.arrow.up.left", label: "Collapse to recent clips") {
                        controller.collapse()
                    }
                } else {
                    IconButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Expand to full history") {
                        controller.expand()
                    }
                }
            }
            IconButton(symbol: "xmark", label: "Close Koppy") { controller.dismiss() }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) { hairline }
    }

    private var hairline: some View {
        Rectangle().fill(style.separator).frame(height: 0.5)
    }

    private func statusBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .foregroundStyle(style.accent)
                .accessibilityHidden(true)
            Text(text)
                .font(style.font(12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let action = controller.statusAction {
                Button(action.title) { action.perform() }
                    .buttonStyle(.borderless)
                    .font(style.font(12, .semibold))
                    .foregroundStyle(style.accent)
            }
            IconButton(symbol: "xmark", label: "Dismiss status") { controller.statusText = nil }
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: style.rowRadius, style: .continuous).fill(style.banner))
        .overlay(RoundedRectangle(cornerRadius: style.rowRadius, style: .continuous)
            .stroke(style.border, lineWidth: 0.5))
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }

    // MARK: Search and filters

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(style.secondary)
                .accessibilityHidden(true)
            TextField(controller.isExpanded ? "Search clips, or try type:link" : "Search recent clips",
                      text: $controller.searchText)
                .textFieldStyle(.plain)
                .font(style.font(13))
                .focused($searchFocused)
                .accessibilityLabel("Search clips")
                .accessibilityHint(controller.isExpanded
                                   ? "Supports type: and app: filters, for example type:link app:Safari"
                                   : "Searches recent clips")
            if !controller.searchText.isEmpty {
                IconButton(symbol: "xmark.circle.fill", label: "Clear search") { controller.searchText = "" }
            } else if !searchFocused {
                Keycap(glyph: "/", spoken: "Slash")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: style.rowRadius, style: .continuous).fill(style.tile))
        .overlay(RoundedRectangle(cornerRadius: style.rowRadius, style: .continuous)
            .stroke(searchFocused ? style.accent : style.border, lineWidth: searchFocused ? 1.5 : 0.5))
    }

    private var filtersActive: Bool {
        !controller.searchText.isEmpty || !controller.kindFilter.isEmpty
            || !controller.sourceFilter.isEmpty || controller.favoritesOnly
    }

    private var searchAndFilters: some View {
        VStack(spacing: 8) {
            searchField
            if !controller.parsedSearch.chips.isEmpty {
                HStack(spacing: 6) {
                    ForEach(controller.parsedSearch.chips) { token in
                        Button { controller.removeSearchChip(token) } label: {
                            HStack(spacing: 4) {
                                Text(token.label).font(style.font(11, .medium))
                                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                            }
                            .foregroundStyle(style.accent)
                            .padding(.horizontal, 8)
                            .frame(height: 20)
                            .background(Capsule().fill(style.rowSelected))
                            .overlay(Capsule().stroke(style.accent.opacity(0.5), lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Filter \(token.label)")
                        .accessibilityHint("Removes this filter")
                    }
                    Spacer(minLength: 0)
                }
            }
            HStack(spacing: 6) {
                chip("All", selected: controller.kindFilter.isEmpty) { controller.kindFilter = "" }
                ForEach(ClipKind.allCases) { kind in
                    chip(kind.label, selected: controller.kindFilter == kind.rawValue) {
                        controller.kindFilter = kind.rawValue
                    }
                }
                Spacer(minLength: 0)
                IconButton(symbol: controller.favoritesOnly ? "star.fill" : "star",
                           label: "Show favorites only", active: controller.favoritesOnly) {
                    controller.toggleFavoritesOnly()
                }
                Menu {
                    Button("All apps") { controller.sourceFilter = "" }
                    Divider()
                    ForEach(controller.sourceApps, id: \.self) { app in
                        Button(app) { controller.sourceFilter = app }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(controller.sourceFilter.isEmpty ? style.secondary : style.accent)
                        .frame(width: 26, height: 26)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(controller.sourceFilter.isEmpty ? "Filter by app" : "App: \(controller.sourceFilter)")
                .accessibilityLabel("Filter by source app")
                .accessibilityValue(controller.sourceFilter.isEmpty ? "All apps" : controller.sourceFilter)
                if filtersActive {
                    IconButton(symbol: "arrow.counterclockwise", label: "Reset search and filters") {
                        controller.searchText = ""
                        controller.kindFilter = ""
                        controller.sourceFilter = ""
                        controller.favoritesOnly = false
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(style.font(12, .medium))
                .foregroundStyle(selected ? style.onAccent : style.text)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(selected ? style.accent : style.tile))
                .overlay(Capsule().stroke(selected ? .clear : style.border, lineWidth: 0.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Clip list

    @ViewBuilder
    private func clipList(_ listing: Listing) -> some View {
        if listing.isEmpty {
            emptyState
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        ForEach(listing.sections) { section in
                            Section {
                                sectionBody(section, listing: listing)
                            } header: {
                                if controller.isExpanded { sectionHeader(section.title) }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .onChange(of: controller.selectedClipID) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func sectionBody(_ section: ClipSection, listing: Listing) -> some View {
        if layout == .grid {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(section.clips) { clip in
                    clipTile(clip, listing: listing)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        } else {
            LazyVStack(spacing: style.rowSpacing) {
                ForEach(section.clips) { clip in
                    clipRow(clip, listing: listing)
                }
            }
            .padding(.horizontal, 8)
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(style.font(11, .semibold))
            .foregroundStyle(style.secondary)
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(style.solid ? style.solidSurface : style.tint)
            .accessibilityAddTraits(.isHeader)
    }

    private var emptyState: some View {
        VStack(spacing: 9) {
            Image(systemName: controller.isExpanded ? "line.3.horizontal.decrease.circle" : "clipboard")
                .font(.system(size: 29, weight: .light))
                .foregroundStyle(style.secondary)
                .accessibilityHidden(true)
            Text(emptyTitle)
                .font(style.font(14, .semibold))
            Text(emptyMessage)
                .font(style.font(12))
                .foregroundStyle(style.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
        .accessibilityElement(children: .combine)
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

    // MARK: Row and tile

    /// List rows are flat (fill only when selected or hovered); tiles are always cards.
    private func rowFill(_ id: UUID, selected: Bool, tile: Bool) -> Color {
        if selected { return style.rowSelected }
        if tile { return hoveredID == id ? style.tileHover : style.tile }
        return hoveredID == id ? style.rowHover : .clear
    }

    private func kindTag(_ clip: ClipRecord) -> String? {
        if clip.isSensitive { return "private" }
        switch clip.kind {
        case .text: return nil
        case .link: return "link"
        case .image: return "img"
        case .files: return "files"
        }
    }

    private func kindName(_ clip: ClipRecord) -> String {
        if clip.isSensitive { return "private item" }
        switch clip.kind {
        case .text: return "text"
        case .link: return "link"
        case .image: return "image"
        case .files: return "files"
        }
    }

    private func accessibilityText(_ clip: ClipRecord, number: Int?) -> String {
        let prefix = number.map { "Clip \($0), " } ?? ""
        let body = clip.isSensitive ? "preview hidden" : clip.preview
        return "\(prefix)\(kindName(clip)), \(body), from \(clip.sourceApp)"
    }

    private func numberSlot(_ number: Int?) -> some View {
        Group {
            if let number {
                if style.terminal {
                    Text("\(number)")
                        .font(style.font(12, .medium))
                        .foregroundStyle(style.accent)
                        .accessibilityLabel("\(number)")
                } else {
                    Keycap(glyph: "\(number)", spoken: "\(number)")
                }
            } else {
                Color.clear
            }
        }
        .frame(width: style.terminal ? 14 : 19, height: 19)
    }

    private func favoriteButton(_ clip: ClipRecord) -> some View {
        IconButton(symbol: clip.isFavorite ? "star.fill" : "star",
                   label: clip.isFavorite ? "Remove from favorites" : "Add to favorites",
                   active: clip.isFavorite) {
            controller.toggleFavorite(clip)
        }
    }

    private func clipRow(_ clip: ClipRecord, listing: Listing) -> some View {
        let selected = listing.selected?.id == clip.id
        let number = listing.numbers[clip.id]
        return HStack(spacing: 0) {
            Button {
                controller.selectedClipID = clip.id
                controller.paste(clip)
            } label: {
                HStack(alignment: .center, spacing: 9) {
                    numberSlot(number)
                    Image(systemName: symbol(for: clip))
                        .font(.system(size: 14))
                        .foregroundStyle(style.iconColor(selected: selected))
                        .frame(width: 20)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        if clip.kind == .image && !clip.isSensitive,
                           let image = ThumbnailCache.image(for: clip, store: store) {
                            HStack(spacing: 8) {
                                Image(nsImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 48, height: 34)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                Text(clip.preview).lineLimit(1)
                            }
                            .font(style.clipFont(13))
                        } else {
                            HStack(spacing: 6) {
                                Text(clip.isSensitive ? (style.terminal ? "••••••••••" : "Private item") : clip.preview)
                                    .font(style.clipFont(13))
                                    .lineLimit(controller.isExpanded ? 2 : 1)
                                if style.terminal, let tag = kindTag(clip) {
                                    Text(tag)
                                        .font(style.font(10))
                                        .foregroundStyle(style.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(RoundedRectangle(cornerRadius: 3).fill(style.keycap))
                                }
                            }
                        }
                        Text(clip.isSensitive ? "Preview hidden" : clip.sourceApp)
                            .font(style.font(11))
                            .foregroundStyle(style.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10)
                .padding(.vertical, controller.isExpanded ? style.rowPadding : style.compactRowPadding)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityText(clip, number: number))
            .accessibilityHint("Pastes this clip")
            favoriteButton(clip)
                .padding(.horizontal, 4)
                .opacity(clip.isFavorite || selected || hoveredID == clip.id ? 1 : 0)
        }
        .background(RoundedRectangle(cornerRadius: style.rowRadius, style: .continuous)
            .fill(rowFill(clip.id, selected: selected, tile: false)))
        .overlay(alignment: .leading) {
            if style.terminal && selected {
                Rectangle().fill(style.accent).frame(width: 2)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: style.rowRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: style.rowRadius, style: .continuous)
            .stroke(selected ? style.accent.opacity(style.selectionStrokeOpacity) : .clear,
                    lineWidth: style.selectionStroke))
        .onHover { hoveredID = $0 ? clip.id : (hoveredID == clip.id ? nil : hoveredID) }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .modifier(ClipActions(controller: controller, clip: clip))
        .id(clip.id)
    }

    private func clipTile(_ clip: ClipRecord, listing: Listing) -> some View {
        let selected = listing.selected?.id == clip.id
        let number = listing.numbers[clip.id]
        let lines = controller.isExpanded ? 4 : 3
        return Button {
            controller.selectedClipID = clip.id
            controller.paste(clip)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    if let number { Keycap(glyph: "\(number)", spoken: "\(number)") }
                    Image(systemName: symbol(for: clip))
                        .font(.system(size: 14))
                        .foregroundStyle(style.iconColor(selected: selected))
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                .frame(height: 22)
                if clip.kind == .image && !clip.isSensitive,
                   let image = ThumbnailCache.image(for: clip, store: store) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 72)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: max(style.rowRadius - 4, 4), style: .continuous))
                } else {
                    Text(clip.isSensitive ? "Private item" : clip.preview)
                        .font(style.clipFont(12))
                        .lineLimit(lines)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                Spacer(minLength: 0)
                Text(clip.isSensitive ? "Preview hidden" : clip.sourceApp)
                    .font(style.font(11))
                    .foregroundStyle(style.secondary)
                    .lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: style.rowRadius + 2, style: .continuous)
                .fill(rowFill(clip.id, selected: selected, tile: true)))
            .overlay(RoundedRectangle(cornerRadius: style.rowRadius + 2, style: .continuous)
                .stroke(selected ? style.accent.opacity(style.selectionStrokeOpacity) : .clear,
                        lineWidth: style.selectionStroke))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) { favoriteButton(clip).padding(5) }
        .onHover { hoveredID = $0 ? clip.id : (hoveredID == clip.id ? nil : hoveredID) }
        .accessibilityLabel(accessibilityText(clip, number: number))
        .accessibilityHint("Pastes this clip")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .modifier(ClipActions(controller: controller, clip: clip))
        .id(clip.id)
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

    // MARK: Footer

    private func footer(_ listing: Listing) -> some View {
        HStack(spacing: 12) {
            if controller.isExpanded {
                if controller.confirmingClear {
                    Text("Clear recent history? Favorites stay saved.").font(style.font(11))
                    Spacer(minLength: 0)
                    Button("Cancel") { controller.confirmingClear = false }
                    Button("Clear recent", role: .destructive) { controller.clearHistory() }
                } else {
                    Text("\(store.clips.count) saved")
                        .font(style.font(11))
                        .foregroundStyle(style.secondary)
                    Spacer(minLength: 0)
                    Button("Capture") { controller.captureScreenshot() }
                    Button("Clear recent") { controller.confirmingClear = true }
                    IconButton(symbol: "gearshape", label: "Settings") { controller.openSettings() }
                }
            } else {
                KeyHint(glyph: "⏎", spoken: "Return", label: "Paste", showLabel: controller.showKeyLabels) {
                    if let clip = listing.selected { controller.paste(clip) }
                }
                KeyHint(glyph: "⌥⏎", spoken: "Option Return", label: "Copy only", showLabel: controller.showKeyLabels) {
                    if let clip = listing.selected { controller.copyOnly(clip) }
                }
                Spacer(minLength: 0)
                KeyHint(glyph: "/", spoken: "Slash", label: "Search", showLabel: controller.showKeyLabels) {
                    controller.focusSearch()
                }
            }
        }
        .font(style.font(11))
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(style.band)
        .overlay(alignment: .top) { hairline }
    }

    // MARK: Settings

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Appearance").font(style.font(14, .semibold))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                        ForEach(KoppyTheme.allCases) { option in themeCard(option) }
                    }
                    Text("System uses Frost in light mode and Smoke in dark mode.")
                        .font(style.font(11))
                        .foregroundStyle(style.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Transparency")
                            Spacer(minLength: 8)
                            Text(controller.reduceTransparency ? "Off (Reduce Transparency is on)"
                                 : "\(Int((controller.transparency * 100).rounded()))%")
                                .foregroundStyle(style.secondary)
                        }
                        Slider(value: $controller.transparency, in: 0...1)
                            .disabled(controller.reduceTransparency)
                            .onChange(of: controller.transparency) { _, _ in controller.saveAppearance() }
                            .accessibilityLabel("Transparency")
                            .accessibilityValue("\(Int((controller.transparency * 100).rounded())) percent")
                        HStack {
                            Text("Solid").font(style.font(11)).foregroundStyle(style.secondary)
                            Spacer()
                            Text("Clear").font(style.font(11)).foregroundStyle(style.secondary)
                        }
                    }
                    layoutPicker("Compact layout", selection: $controller.compactLayout)
                    layoutPicker("Expanded layout", selection: $controller.expandedLayout)
                }
                hairline
                VStack(alignment: .leading, spacing: 10) {
                    Text("Preferences").font(style.font(14, .semibold))
                    Toggle("Play sound when using a clip", isOn: $controller.soundEnabled)
                        .onChange(of: controller.soundEnabled) { _, _ in controller.saveSound() }
                    Toggle("Launch Koppy at login", isOn: Binding(
                        get: { controller.launchAtLogin },
                        set: { controller.setLaunchAtLogin($0) }
                    ))
                    Text("Koppy runs without a menu bar icon. Open it with the global shortcut or from Finder.")
                        .font(style.font(12))
                        .foregroundStyle(style.secondary)
                }
                hairline
                VStack(alignment: .leading, spacing: 9) {
                    Text("Global shortcut").font(style.font(14, .semibold))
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
                        .font(style.font(11))
                        .foregroundStyle(style.secondary)
                }
                hairline
                VStack(alignment: .leading, spacing: 9) {
                    Text("Sensitive source apps").font(style.font(14, .semibold))
                    TextField("Bundle IDs, separated by commas", text: $controller.sensitiveApps)
                    Button("Save app list") { controller.saveSensitiveApps() }
                    Text("Matching clips are encrypted and shown without a preview. You can also mark any clip sensitive from its context menu. Unrecognized secrets may be saved as normal history.")
                        .font(style.font(11))
                        .foregroundStyle(style.secondary)
                }
                hairline
                Button("Quit Koppy") { NSApp.terminate(nil) }
            }
            .font(style.font(12))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func themeCard(_ option: KoppyTheme) -> some View {
        let preview = KoppyStyle(theme: option, systemDark: scheme == .dark,
                                 reduceTransparency: true, increaseContrast: false)
        let chosen = controller.theme == option
        return Button {
            controller.theme = option
            controller.saveAppearance()
        } label: {
            HStack(spacing: 8) {
                Circle().fill(preview.accent).frame(width: 12, height: 12)
                Text(option.displayName)
                    .font(preview.font(12, .medium))
                    .foregroundStyle(preview.text)
                Spacer(minLength: 0)
                if chosen {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(preview.accent)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: preview.rowRadius, style: .continuous).fill(preview.solidSurface))
            .overlay(RoundedRectangle(cornerRadius: preview.rowRadius, style: .continuous)
                .stroke(chosen ? style.accent : style.border, lineWidth: chosen ? 2 : 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(option.displayName) theme")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func layoutPicker(_ title: String, selection: Binding<ClipLayout>) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Picker(title, selection: selection) {
                ForEach(ClipLayout.allCases) { option in Text(option.displayName).tag(option) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 140)
            .onChange(of: selection.wrappedValue) { _, _ in controller.saveAppearance() }
        }
    }
}

/// Context menu and VoiceOver custom actions for a clip, so every action is reachable
/// without a pointer.
private struct ClipActions: ViewModifier {
    let controller: KoppyController
    let clip: ClipRecord

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button("Copy only") { controller.copyOnly(clip) }
                if !clip.isSensitive {
                    Button("Mark sensitive") { controller.markSensitive(clip) }
                }
                Button("Delete", role: .destructive) { controller.requestDelete(clip) }
            }
            .accessibilityAction(named: "Copy only") { controller.copyOnly(clip) }
            .accessibilityAction(named: clip.isFavorite ? "Remove from favorites" : "Add to favorites") {
                controller.toggleFavorite(clip)
            }
            .accessibilityAction(named: "Delete") { controller.requestDelete(clip) }
    }
}
