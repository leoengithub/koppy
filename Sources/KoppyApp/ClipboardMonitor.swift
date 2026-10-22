import AppKit
import Foundation
import KoppyCore

@MainActor
final class ClipboardMonitor {
    private let store: HistoryStore
    private let onError: (String) -> Void
    private var timer: Timer?
    private var lastChangeCount = -1

    init(store: HistoryStore, onError: @escaping (String) -> Void) {
        self.store = store
        self.onError = onError
    }

    func start() {
        scan()
        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.scan() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func ignoreCurrentClipboard() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    private func scan() {
        let board = NSPasteboard.general
        guard board.changeCount != lastChangeCount else { return }
        lastChangeCount = board.changeCount
        guard let draft = draft(from: board) else { return }
        do {
            try store.add(draft)
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func draft(from board: NSPasteboard) -> ClipDraft? {
        let app = NSWorkspace.shared.frontmostApplication
        let appName = app?.localizedName ?? "Unknown app"
        let bundleID = app?.bundleIdentifier
        let markedTypes = Set(board.types?.map(\.rawValue) ?? [])
        let sensitiveMarkers = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
        let configuredIDs = Set((UserDefaults.standard.string(forKey: "sensitiveApps") ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        let sensitive = sensitiveMarkers.contains(where: { markedTypes.contains($0) })
            || (bundleID.map { configuredIDs.contains($0) } ?? false)

        let fileURLs = (board.pasteboardItems ?? []).compactMap { item -> URL? in
            guard let value = item.string(forType: .fileURL), let url = URL(string: value),
                  url.isFileURL else { return nil }
            return url
        }
        if !fileURLs.isEmpty {
            let paths = fileURLs.map(\.path)
            guard let data = try? JSONEncoder().encode(paths) else { return nil }
            return ClipDraft(kind: .files, data: data,
                             preview: fileURLs.count == 1 ? fileURLs[0].lastPathComponent : "\(fileURLs.count) files",
                             sourceApp: appName, sourceBundleID: bundleID, isSensitive: sensitive)
        }

        if let image = NSImage(pasteboard: board),
           let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            let preview = "Image · \(bitmap.pixelsWide) × \(bitmap.pixelsHigh)"
            return ClipDraft(kind: .image, data: png, preview: preview,
                             sourceApp: appName, sourceBundleID: bundleID, isSensitive: sensitive)
        }

        guard let text = board.string(forType: .string), !text.isEmpty else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind: ClipKind = (URL(string: trimmed).map { ["http", "https"].contains($0.scheme ?? "") } ?? false)
            ? .link : .text
        let preview = trimmed.replacingOccurrences(of: "\n", with: " ")
        return ClipDraft(kind: kind, data: Data(text.utf8),
                         preview: String(preview.prefix(220)), sourceApp: appName,
                         sourceBundleID: bundleID, isSensitive: sensitive)
    }
}
