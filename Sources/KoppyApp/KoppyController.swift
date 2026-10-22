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
    @Published var searchText = ""
    @Published var kindFilter = ""
    @Published var sourceFilter = ""
    @Published var favoritesOnly = false
    @Published var selectedClipID: UUID?
    @Published var statusText: String?
    @Published var confirmingClear = false
    @Published var favoritePendingDeletion: ClipRecord?
    @Published var soundEnabled = UserDefaults.standard.object(forKey: "soundEnabled") as? Bool ?? true
    @Published var sensitiveApps = UserDefaults.standard.string(forKey: "sensitiveApps") ?? ""
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    @Published var shortcutKeyCode = UInt32(UserDefaults.standard.object(forKey: "shortcutKeyCode") as? Int ?? 9)
    @Published var shortcutControl = UserDefaults.standard.object(forKey: "shortcutControl") as? Bool ?? true
    @Published var shortcutOption = UserDefaults.standard.object(forKey: "shortcutOption") as? Bool ?? true
    @Published var shortcutCommand = UserDefaults.standard.object(forKey: "shortcutCommand") as? Bool ?? false
    @Published var shortcutShift = UserDefaults.standard.object(forKey: "shortcutShift") as? Bool ?? false

    private var panel: PanelController?
    private var monitor: ClipboardMonitor?
    private var hotKey: HotKeyController?
    private var appActivationObserver: NSObjectProtocol?
    private var keyMonitor: Any?
    private var lastExternalApp: NSRunningApplication?
    private var pendingSensitiveClipboardCount: Int?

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
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    var visibleClips: [ClipRecord] {
        if isExpanded {
            return store.search(searchText,
                                kind: ClipKind(rawValue: kindFilter),
                                source: sourceFilter.isEmpty ? nil : sourceFilter,
                                favoritesOnly: favoritesOnly)
        }
        return Array(store.clips.filter { !favoritesOnly || $0.isFavorite }.prefix(6))
    }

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
        selectedClipID = visibleClips.first?.id
        panel?.showCompact()
    }

    func expand() {
        isExpanded = true
        showingSettings = false
        selectedClipID = visibleClips.first?.id
        panel?.expand()
    }

    func collapse() {
        isExpanded = false
        showingSettings = false
        selectedClipID = visibleClips.first?.id
        panel?.collapse()
    }

    func toggleFavoritesOnly() {
        favoritesOnly.toggle()
        selectedClipID = visibleClips.first?.id
    }

    func dismiss() { panel?.hide() }

    func paste(_ clip: ClipRecord) { use(clip, copyOnly: false) }
    func copyOnly(_ clip: ClipRecord) { use(clip, copyOnly: true) }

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

    func delete(_ clip: ClipRecord) {
        do { try store.delete(clip); selectedClipID = visibleClips.first?.id }
        catch { statusText = error.localizedDescription }
    }

    func clearHistory() {
        do {
            try store.clearUnfavorited()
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

    private func handleKey(_ event: NSEvent) -> Bool {
        guard panel?.window.isKeyWindow == true, !showingSettings else { return false }
        switch event.keyCode {
        case 53: dismiss(); return true // Escape
        case 125, 126:
            let clips = visibleClips
            guard !clips.isEmpty else { return true }
            let current = clips.firstIndex(where: { $0.id == selectedClipID }) ?? 0
            let next = event.keyCode == 125 ? min(current + 1, clips.count - 1) : max(current - 1, 0)
            selectedClipID = clips[next].id
            return true
        case 36: // Return
            if let clip = selectedClip { paste(clip) }
            return true
        case 8 where event.modifierFlags.contains(.command): // Command-C
            if let clip = selectedClip { copyOnly(clip) }
            return true
        default: return false
        }
    }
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
