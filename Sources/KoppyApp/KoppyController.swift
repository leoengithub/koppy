import AppKit
import ApplicationServices
import Carbon
import KoppyCore
import ServiceManagement
import SwiftUI

@MainActor
final class KoppyController: NSObject, NSApplicationDelegate, ObservableObject {
    let store = HistoryStore()

    @Published var isExpanded = false
    @Published var showingSettings = false
    @Published var searchText = "" { didSet { if searchText != oldValue { selectedClipID = visibleClips.first?.id } } }
    @Published var kindFilter = "" { didSet { if kindFilter != oldValue { selectedClipID = visibleClips.first?.id } } }
    @Published var sourceFilter = "" { didSet { if sourceFilter != oldValue { selectedClipID = visibleClips.first?.id } } }
    @Published var favoritesOnly = false
    @Published var selectedClipID: UUID?
    @Published var statusText: String? { didSet { if !keepingStatusAction { statusAction = nil } } }
    /// Optional button shown with `statusText` (e.g. Undo after a delete).
    @Published private(set) var statusAction: StatusAction?
    @Published var confirmingClear = false
    @Published var favoritePendingDeletion: ClipRecord?
    @Published var soundEnabled = UserDefaults.standard.object(forKey: "soundEnabled") as? Bool ?? true
    @Published var sensitiveApps = UserDefaults.standard.string(forKey: "sensitiveApps") ?? ""
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    @Published var theme = KoppyTheme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .system
    @Published var compactLayout = ClipLayout(rawValue: UserDefaults.standard.string(forKey: "compactLayout") ?? "") ?? .list
    @Published var expandedLayout = ClipLayout(rawValue: UserDefaults.standard.string(forKey: "expandedLayout") ?? "") ?? .list
    /// 0 = most opaque wash, 1 = most see-through. Ignored under Reduce Transparency.
    @Published var transparency = UserDefaults.standard.object(forKey: "transparency") as? Double ?? 0.65
    @Published var reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    @Published var increaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast

    /// Compact search field is hidden until revealed; the expanded panel always shows it.
    @Published var searchVisible = false
    /// Bumped to ask the view to focus the search field.
    @Published var searchFocusToken = 0
    /// Bumped when the controller resigns search focus (Esc, Return paste).
    @Published var searchBlurToken = 0
    /// Number of tile columns in the active grid; set by the view for 2D arrow navigation.
    @Published var gridColumns = 1
    @Published private(set) var pasteCount = UserDefaults.standard.integer(forKey: "pasteCount")

    @Published var shortcutKeyCode = UInt32(UserDefaults.standard.object(forKey: "shortcutKeyCode") as? Int ?? 9)
    @Published var shortcutControl = UserDefaults.standard.object(forKey: "shortcutControl") as? Bool ?? true
    @Published var shortcutOption = UserDefaults.standard.object(forKey: "shortcutOption") as? Bool ?? true
    @Published var shortcutCommand = UserDefaults.standard.object(forKey: "shortcutCommand") as? Bool ?? false
    @Published var shortcutShift = UserDefaults.standard.object(forKey: "shortcutShift") as? Bool ?? false

    private var panel: PanelController?
    private var monitor: ClipboardMonitor?
    private var hotKey: HotKeyController?
    private var appActivationObserver: NSObjectProtocol?
    private var accessibilityObserver: NSObjectProtocol?
    private var keyMonitor: Any?
    private var lastExternalApp: NSRunningApplication?
    private var pendingSensitiveClipboardCount: Int?
    private var keepingStatusAction = false
    private var pendingDeletions: [HistoryStore.DeletedClip] = []
    static let undoWindow: TimeInterval = 6

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let error = store.loadError {
            statusText = "Saved history could not be read. Koppy is read-only: \(error)"
        }
        lastExternalApp = NSWorkspace.shared.frontmostApplication
        appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] notice in
            guard let app = notice.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            DispatchQueue.main.async { self?.lastExternalApp = app }
        }
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAccessibilityOptions() }
        }
        panel = PanelController(owner: self)
        monitor = ClipboardMonitor(store: store) { [weak self] error in
            self?.statusText = "Capture failed: \(error)"
        }
        monitor?.start()
        hotKey = HotKeyController { [weak self] in self?.togglePanel() }
        registerShortcut()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKey(event) == true ? nil : event
        }
        openCompact()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.stop()
        hotKey?.stop()
        if let appActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivationObserver)
        }
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        for deleted in pendingDeletions { store.purge(deleted) }
        pendingDeletions.removeAll()
    }

    private func refreshAccessibilityOptions() {
        reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        increaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }

    static let compactLimit = QuickPick.maxRows

    /// Clips matching the current search and filters, grouped by day (expanded view).
    /// In the compact panel everything is one "Recent" section.
    var sections: [ClipSection] {
        if isExpanded {
            let matches = store.search(searchText,
                                       kind: ClipKind(rawValue: kindFilter),
                                       source: sourceFilter.isEmpty ? nil : sourceFilter,
                                       favoritesOnly: favoritesOnly)
            return ClipSection.group(matches, now: now())
        }
        // The compact field filters by text only; type/app chips belong to the expanded panel.
        let recent = Array(store.search(searchText, favoritesOnly: favoritesOnly).prefix(Self.compactLimit))
        return recent.isEmpty ? [] : [ClipSection(id: "recent", title: "Recent", clips: recent)]
    }

    /// The search text parsed for `type:` / `app:` hint chips.
    var parsedSearch: SearchQuery { SearchQuery(searchText) }

    func removeSearchChip(_ chip: SearchChip) {
        searchText = parsedSearch.removing(chip)
    }

    /// Rows in on-screen order.
    var visibleClips: [ClipRecord] { sections.flatMap(\.clips) }

    /// The rows digits 1-9 paste: always the first nine rows on screen.
    var quickPickClips: [ClipRecord] { QuickPick.clips(from: visibleClips) }

    func rowNumber(for clip: ClipRecord) -> Int? { QuickPick.rowNumber(for: clip.id, in: visibleClips) }

    /// Key numbers are shown until the user has pasted three times.
    var showKeyLabels: Bool { pasteCount < 3 }

    var activeLayout: ClipLayout { isExpanded ? expandedLayout : compactLayout }

    /// Injectable clock for section headings.
    var now: () -> Date = Date.init

    var sourceApps: [String] {
        Array(Set(store.clips.map(\.sourceApp))).sorted()
    }

    var selectedClip: ClipRecord? {
        visibleClips.first(where: { $0.id == selectedClipID }) ?? visibleClips.first
    }

    func togglePanel() {
        if panel?.isShowing == true {
            panel?.hide()
        } else {
            openCompact()
        }
    }

    func openCompact() {
        isExpanded = false
        showingSettings = false
        searchText = ""
        searchVisible = false
        selectedClipID = visibleClips.first?.id
        panel?.showCompact()
    }

    func expand() {
        isExpanded = true
        showingSettings = false
        searchVisible = true
        selectedClipID = visibleClips.first?.id
        panel?.expand()
        blurSearchUnlessRequested()
    }

    func collapse() {
        isExpanded = false
        showingSettings = false
        searchVisible = !searchText.isEmpty
        selectedClipID = visibleClips.first?.id
        panel?.collapse()
        blurSearchUnlessRequested()
    }

    func toggleExpanded() { isExpanded ? collapse() : expand() }

    func openSettings() {
        if !isExpanded { expand() }
        showingSettings = true
    }

    /// Reveals the search field if needed and moves keyboard focus into it.
    func focusSearch(seed: String? = nil) {
        searchVisible = true
        if let seed { searchText += seed }
        searchFocusToken += 1
        panel?.focusSearchField()
    }

    func blurSearch() {
        panel?.blurSearch()
        searchBlurToken += 1
    }

    /// The expanded panel must open with the list, not the search field, focused.
    private func blurSearchUnlessRequested() {
        let token = searchFocusToken
        for delay in [0.0, 0.08] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, token == self.searchFocusToken else { return }
                self.panel?.blurSearch()
            }
        }
    }

    func toggleFavoritesOnly() {
        favoritesOnly.toggle()
        selectedClipID = visibleClips.first?.id
    }

    func dismiss() { panel?.hide() }

    func paste(_ clip: ClipRecord) { use(clip, copyOnly: false) }
    func copyOnly(_ clip: ClipRecord) { use(clip, copyOnly: true) }

    func showStatus(_ text: String, action: StatusAction? = nil) {
        keepingStatusAction = true
        statusText = text
        statusAction = action
        keepingStatusAction = false
    }

    private func use(_ clip: ClipRecord, copyOnly: Bool) {
        do {
            let bytes = try store.payload(for: clip)
            let board = NSPasteboard.general
            let written: Bool
            switch clip.kind {
            case .text, .link:
                board.clearContents()
                written = board.setString(String(decoding: bytes, as: UTF8.self), forType: .string)
            case .image:
                guard let image = NSImage(data: bytes) else {
                    statusText = "The saved image could not be opened."
                    return
                }
                board.clearContents()
                written = board.writeObjects([image])
            case .files:
                let paths = try JSONDecoder().decode([String].self, from: bytes)
                let urls = paths.map { URL(fileURLWithPath: $0) }
                guard urls.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else {
                    statusText = "A saved file has moved or been deleted."
                    return
                }
                board.clearContents()
                written = board.writeObjects(urls.map { $0 as NSURL })
            }
            guard written else {
                statusText = "macOS could not copy this clip."
                return
            }
            monitor?.ignoreCurrentClipboard()
            if !copyOnly { recordPaste() }
            if clip.isSensitive { scheduleSensitiveClear(changeCount: board.changeCount) }
            if soundEnabled { NSSound.beep() }
            if copyOnly {
                statusText = clip.isSensitive ? "Copied privately. The clipboard clears in 30 seconds if unchanged." : "Copied to clipboard."
                return
            }
            guard AXIsProcessTrusted() else {
                let options: NSDictionary = ["AXTrustedCheckOptionPrompt" as NSString: true]
                _ = AXIsProcessTrustedWithOptions(options)
                statusText = "Copied only. Enable Koppy in System Settings → Privacy & Security → Accessibility to paste automatically."
                return
            }
            guard let app = lastExternalApp,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  app.activate(options: []) else {
                statusText = "Copied only. Open the target app and paste there."
                return
            }
            // The panel holds keyboard focus, so it must close before Paste is sent.
            panel?.hide()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                guard let self else { return }
                if self.sendPasteEvent() {
                    self.statusText = nil
                } else {
                    self.statusText = "Copied only. Koppy could not send Paste to the target app."
                    self.panel?.window.makeKeyAndOrderFront(nil)
                }
            }
        } catch {
            statusText = error.localizedDescription
        }
    }

    private func recordPaste() {
        pasteCount += 1
        UserDefaults.standard.set(pasteCount, forKey: "pasteCount")
    }

    private func sendPasteEvent() -> Bool {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false) else {
            return false
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    private func scheduleSensitiveClear(changeCount: Int) {
        pendingSensitiveClipboardCount = changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self,
                  self.pendingSensitiveClipboardCount == changeCount,
                  NSPasteboard.general.changeCount == changeCount else { return }
            NSPasteboard.general.clearContents()
            self.monitor?.ignoreCurrentClipboard()
            self.pendingSensitiveClipboardCount = nil
        }
    }

    func markSensitive(_ clip: ClipRecord) {
        do { try store.markSensitive(clip); statusText = "Clip marked private and encrypted." }
        catch { statusText = error.localizedDescription }
    }

    func toggleFavorite(_ clip: ClipRecord) {
        do {
            try store.setFavorite(clip, to: !clip.isFavorite)
            if !visibleClips.contains(where: { $0.id == selectedClipID }) {
                selectedClipID = visibleClips.first?.id
            }
        } catch { statusText = error.localizedDescription }
    }

    func requestDelete(_ clip: ClipRecord) {
        if clip.isFavorite { favoritePendingDeletion = clip }
        else { delete(clip) }
    }

    func confirmDeleteFavorite() {
        guard let clip = favoritePendingDeletion else { return }
        favoritePendingDeletion = nil
        delete(clip)
    }

    /// Soft delete: the clip leaves history now but can be restored for `undoWindow` seconds.
    func delete(_ clip: ClipRecord) {
        do {
            guard let deleted = try store.softDelete(clip) else { return }
            pendingDeletions.append(deleted)
            selectedClipID = visibleClips.first?.id
            offerUndo()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.undoWindow) { [weak self] in
                self?.finalizeDeletion(deleted)
            }
        } catch { statusText = error.localizedDescription }
    }

    var canUndoDelete: Bool { !pendingDeletions.isEmpty }

    func undoDelete() {
        guard let deleted = pendingDeletions.popLast() else { return }
        do {
            if try store.restore(deleted) {
                selectedClipID = deleted.clip.id
                statusText = "Clip restored."
            } else {
                statusText = "A newer copy of that clip is already in history."
            }
        } catch { statusText = error.localizedDescription }
        if canUndoDelete { offerUndo() }
    }

    private func offerUndo() {
        showStatus("Clip deleted.", action: StatusAction(title: "Undo") { [weak self] in self?.undoDelete() })
    }

    private func finalizeDeletion(_ deleted: HistoryStore.DeletedClip) {
        guard let index = pendingDeletions.firstIndex(where: { $0.token == deleted.token }) else { return }
        pendingDeletions.remove(at: index)
        store.purge(deleted)
        if pendingDeletions.isEmpty, statusAction != nil { statusText = nil }
    }

    func clearHistory() {
        do {
            try store.clearUnfavorited()
            // Cleared means gone: nothing may be undone afterwards.
            for deleted in pendingDeletions { store.purge(deleted) }
            pendingDeletions.removeAll()
            selectedClipID = visibleClips.first?.id
            confirmingClear = false
            statusText = "Recent history cleared. Favorites kept."
        } catch { statusText = error.localizedDescription }
    }

    func captureScreenshot() {
        panel?.hide()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Koppy-shot-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-s", "-x", url.path]
        process.terminationHandler = { [weak self] process in
            DispatchQueue.main.async {
                guard let self else { return }
                defer { try? FileManager.default.removeItem(at: url) }
                guard process.terminationStatus == 0,
                      let data = try? Data(contentsOf: url),
                      let image = NSImage(data: data) else {
                    self.statusText = "Screenshot cancelled or unavailable."
                    return
                }
                let draft = ClipDraft(kind: .image, data: data,
                                      preview: "Screenshot · \(Int(image.size.width)) × \(Int(image.size.height))",
                                      sourceApp: "Koppy", sourceBundleID: Bundle.main.bundleIdentifier,
                                      isSensitive: false)
                do { try self.store.add(draft); self.statusText = "Screenshot saved to history." }
                catch { self.statusText = error.localizedDescription }
            }
        }
        do { try process.run() }
        catch { statusText = "Screenshot could not start: \(error.localizedDescription)" }
    }

    func saveSensitiveApps() {
        UserDefaults.standard.set(sensitiveApps, forKey: "sensitiveApps")
        statusText = "Sensitive app IDs saved."
    }

    func saveSound() {
        UserDefaults.standard.set(soundEnabled, forKey: "soundEnabled")
    }

    func saveAppearance() {
        let defaults = UserDefaults.standard
        defaults.set(theme.rawValue, forKey: "theme")
        defaults.set(compactLayout.rawValue, forKey: "compactLayout")
        defaults.set(expandedLayout.rawValue, forKey: "expandedLayout")
        defaults.set(transparency, forKey: "transparency")
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            launchAtLogin = enabled
            statusText = enabled ? "Koppy will launch at login." : "Launch at login disabled."
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            statusText = "Launch at login could not be changed: \(error.localizedDescription)"
        }
    }

    func saveShortcut() {
        let count = [shortcutControl, shortcutOption, shortcutCommand, shortcutShift].filter { $0 }.count
        guard count >= 2 else {
            statusText = "Choose at least two modifier keys for a global shortcut."
            return
        }
        let modifiers = (shortcutControl ? UInt32(controlKey) : 0)
            | (shortcutOption ? UInt32(optionKey) : 0)
            | (shortcutCommand ? UInt32(cmdKey) : 0)
            | (shortcutShift ? UInt32(shiftKey) : 0)
        guard hotKey?.register(keyCode: shortcutKeyCode, modifiers: modifiers) == true else {
            statusText = "That shortcut could not be registered. Try another combination."
            return
        }
        let defaults = UserDefaults.standard
        defaults.set(Int(shortcutKeyCode), forKey: "shortcutKeyCode")
        defaults.set(shortcutControl, forKey: "shortcutControl")
        defaults.set(shortcutOption, forKey: "shortcutOption")
        defaults.set(shortcutCommand, forKey: "shortcutCommand")
        defaults.set(shortcutShift, forKey: "shortcutShift")
        statusText = "Global shortcut updated."
    }

    private func registerShortcut() {
        let modifiers = (shortcutControl ? UInt32(controlKey) : 0)
            | (shortcutOption ? UInt32(optionKey) : 0)
            | (shortcutCommand ? UInt32(cmdKey) : 0)
            | (shortcutShift ? UInt32(shiftKey) : 0)
        if hotKey?.register(keyCode: shortcutKeyCode, modifiers: modifiers) != true {
            statusText = "Global shortcut is unavailable. Launch Koppy from Finder to change it in Settings."
        }
    }

    private func moveSelection(_ move: SelectionMove) {
        let clips = visibleClips
        let current = clips.firstIndex(where: { $0.id == selectedClipID })
        guard let next = SelectionNavigator.move(move, from: current,
                                                 sectionSizes: sections.map { $0.clips.count },
                                                 layout: activeLayout, columns: gridColumns) else { return }
        selectedClipID = clips[next].id
    }

    private func pasteRow(_ number: Int, copyOnly: Bool) {
        let picks = quickPickClips
        guard number >= 1, number <= picks.count else { return }
        selectedClipID = picks[number - 1].id
        if copyOnly { self.copyOnly(picks[number - 1]) } else { paste(picks[number - 1]) }
    }

    private func handleEscape(searchFocused: Bool) {
        var state = SearchBarState(text: searchText, isVisible: searchVisible, isFocused: searchFocused)
        switch state.escape(expanded: isExpanded) {
        case .dismissPanel: dismiss()
        case .clearedText: searchText = state.text
        case .blurredSearch: blurSearch()
        case .hidSearch: searchVisible = false; blurSearch()
        }
    }

    /// Characters that should reveal and seed the compact search field.
    private func seedText(for event: NSEvent) -> String? {
        guard let characters = event.characters, !characters.isEmpty else { return nil }
        let allowed = CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols)
        guard characters.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              !characters.unicodeScalars.contains(where: { (0xF700...0xF8FF).contains($0.value) }),
              characters.rangeOfCharacter(from: .decimalDigits) == nil else { return nil }
        return characters
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let window = panel?.window, window.isKeyWindow else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        let command = flags.contains(.command)
        let option = flags.contains(.option)
        let control = flags.contains(.control)
        let shift = flags.contains(.shift)
        let editor = window.firstResponder as? NSText
        let searchFocused = editor != nil
        let key = event.charactersIgnoringModifiers ?? ""

        // A held key must not repeat an action (delete, paste, copy, expand). Arrow keys and
        // typing inside the search field still repeat.
        if event.isARepeat {
            switch event.keyCode {
            case 123, 124, 125, 126: break
            case 51, 117: if !searchFocused { return true }
            case 36, 76, 48: return true
            default:
                let isDigit = Int(key).map { (1...9).contains($0) } ?? false
                if isDigit && (command || !searchFocused) { return true }
                if command && key == "c" { return true }
            }
        }

        if showingSettings {
            guard event.keyCode == 53 else { return false }
            showingSettings = false
            return true
        }

        switch event.keyCode {
        case 53: // Escape
            handleEscape(searchFocused: searchFocused)
            return true
        case 36, 76: // Return / keypad Enter
            guard let clip = selectedClip else { return true }
            if searchFocused { blurSearch() }
            if option { copyOnly(clip) } else { paste(clip) }
            return true
        case 125, 126:
            moveSelection(event.keyCode == 125 ? .down : .up)
            return true
        case 123, 124:
            guard activeLayout == .grid, !searchFocused, flags.isEmpty else { return false }
            moveSelection(event.keyCode == 123 ? .left : .right)
            return true
        case 48 where flags.isEmpty: // Tab
            guard !searchFocused else { return false }
            toggleExpanded()
            return true
        case 51, 117: // Delete, forward delete
            guard !searchFocused, flags.isEmpty || flags == .command, let clip = selectedClip else { return false }
            requestDelete(clip)
            return true
        default: break
        }

        if command && !option && !control {
            switch key {
            case ",":
                openSettings()
                return true
            case "f":
                focusSearch()
                return true
            case "z" where !shift:
                if let editor, !editor.string.isEmpty { return false }
                guard canUndoDelete else { return false }
                undoDelete()
                return true
            case "c":
                if let editor, editor.selectedRange.length > 0 { return false }
                if let clip = selectedClip { copyOnly(clip) }
                return true
            default: break
            }
        }

        if let digit = Int(key), (1...9).contains(digit) {
            if command && !control && !shift {
                pasteRow(digit, copyOnly: option)
                return true
            }
            if searchFocused || control || shift { return false }
            pasteRow(digit, copyOnly: option)
            return true
        }
        if key == "0", !searchFocused, flags.isEmpty { return true }

        if searchFocused || command || control || option { return false }
        if key == "/" {
            focusSearch()
            return true
        }
        if !isExpanded, let seed = seedText(for: event) {
            focusSearch(seed: seed)
            return true
        }
        return false
    }
}

/// A button shown beside the status banner text.
struct StatusAction {
    let title: String
    let perform: () -> Void
}

@main
struct KoppyMain {
    static func main() {
        let app = NSApplication.shared
        let controller = KoppyController()
        app.delegate = controller
        app.run()
    }
}
