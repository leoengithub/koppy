import Combine
import CryptoKit
import Foundation

public final class HistoryStore: ObservableObject {
    @Published public private(set) var clips: [ClipRecord] = []
    @Published public private(set) var loadError: String?

    private let directory: URL
    private let payloadDirectory: URL
    private let indexURL: URL
    private let keyProvider: () throws -> SymmetricKey
    private let maxRecentCount = 500
    private let maxFavoriteCount = 50

    public init(directory: URL? = nil,
                keyProvider: @escaping () throws -> SymmetricKey = LocalSecretKey.loadOrCreate) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory,
                                                          in: .userDomainMask)[0].appendingPathComponent("Koppy")
        self.directory = base
        self.payloadDirectory = base.appendingPathComponent("clips")
        self.indexURL = base.appendingPathComponent("history.json")
        self.keyProvider = keyProvider
        do {
            try FileManager.default.createDirectory(at: payloadDirectory,
                                                    withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try FileManager.default.setAttributes([.posixPermissions: 0o700],
                                                  ofItemAtPath: base.path)
            try FileManager.default.setAttributes([.posixPermissions: 0o700],
                                                  ofItemAtPath: payloadDirectory.path)
            if FileManager.default.fileExists(atPath: indexURL.path) {
                let data = try Data(contentsOf: indexURL)
                let records = try JSONDecoder().decode([ClipRecord].self, from: data)
                let names = records.map(\.payloadFile)
                guard records.filter(\.isFavorite).count <= maxFavoriteCount,
                      records.filter({ !$0.isFavorite }).count <= maxRecentCount,
                      Set(names).count == names.count,
                      names.allSatisfy(Self.isValidPayloadName) else {
                    throw KoppyStorageError.invalidIndex
                }
                self.clips = records
                sweepOrphanPayloads()
            }
        } catch {
            self.loadError = error.localizedDescription
        }
    }

    public func add(_ draft: ClipDraft) throws {
        try checkWritable()
        guard !draft.data.isEmpty else { return }
        let regularHash = contentHash(kind: draft.kind, data: draft.data)
        let secretHash = clips.contains(where: \.isSensitive) || draft.isSensitive
            ? try protectedHash(kind: draft.kind, data: draft.data) : nil
        let previous = clips.first {
            $0.kind == draft.kind && $0.contentHash == ($0.isSensitive ? secretHash : regularHash)
        }
        let sensitive = draft.isSensitive || (previous?.isSensitive ?? false)
        let hash = sensitive ? try protectedHash(kind: draft.kind, data: draft.data) : regularHash
        let id = UUID()
        let fileName = "\(id.uuidString).payload"
        let data = sensitive ? try seal(draft.data) : draft.data
        let newURL = payloadDirectory.appendingPathComponent(fileName)
        try writePrivate(data, to: newURL)

        let record = ClipRecord(id: id, kind: draft.kind, createdAt: Date(),
                                sourceApp: draft.sourceApp,
                                sourceBundleID: draft.sourceBundleID,
                                preview: sensitive ? "Private item" : draft.preview,
                                contentHash: hash, payloadFile: fileName,
                                isSensitive: sensitive,
                                isFavorite: previous?.isFavorite ?? false)
        var updated = clips.filter { $0.id != previous?.id }
        updated.insert(record, at: 0)
        let (kept, removed) = retainWithinLimits(updated)
        do {
            try persist(kept)
            clips = kept
            for old in [previous].compactMap({ $0 }) + removed {
                try? FileManager.default.removeItem(at: payloadDirectory.appendingPathComponent(old.payloadFile))
            }
        } catch {
            try? FileManager.default.removeItem(at: newURL)
            throw error
        }
    }

    public func payload(for clip: ClipRecord) throws -> Data {
        let url = payloadDirectory.appendingPathComponent(clip.payloadFile)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw KoppyStorageError.missingPayload
        }
        let bytes = try Data(contentsOf: url)
        if clip.isSensitive {
            return try open(bytes)
        }
        return bytes
    }

    public func markSensitive(_ clip: ClipRecord) throws {
        try checkWritable()
        guard !clip.isSensitive else { return }
        guard let index = clips.firstIndex(where: { $0.id == clip.id }) else { return }
        let bytes = try payload(for: clip)
        let hash = try protectedHash(kind: clip.kind, data: bytes)
        let fileName = "\(UUID().uuidString).payload"
        let newURL = payloadDirectory.appendingPathComponent(fileName)
        try writePrivate(try seal(bytes), to: newURL)
        var updated = clips
        updated[index].isSensitive = true
        updated[index].preview = "Private item"
        updated[index].payloadFile = fileName
        updated[index].contentHash = hash
        do {
            try persist(updated)
            clips = updated
            try? FileManager.default.removeItem(at: payloadDirectory.appendingPathComponent(clip.payloadFile))
        } catch {
            try? FileManager.default.removeItem(at: newURL)
            throw error
        }
    }

    public func delete(_ clip: ClipRecord) throws {
        try checkWritable()
        let updated = clips.filter { $0.id != clip.id }
        try persist(updated)
        clips = updated
        try? FileManager.default.removeItem(at: payloadDirectory.appendingPathComponent(clip.payloadFile))
    }

    public func setFavorite(_ clip: ClipRecord, to isFavorite: Bool) throws {
        try checkWritable()
        guard let index = clips.firstIndex(where: { $0.id == clip.id }),
              clips[index].isFavorite != isFavorite else { return }
        if isFavorite && clips.filter(\.isFavorite).count >= maxFavoriteCount {
            throw KoppyStorageError.favoriteLimitReached
        }
        var updated = clips
        updated[index].isFavorite = isFavorite
        if !isFavorite {
            let unstarred = updated.remove(at: index)
            updated.insert(unstarred, at: 0)
        }
        let (kept, removed) = retainWithinLimits(updated)
        try persist(kept)
        clips = kept
        for old in removed {
            try? FileManager.default.removeItem(at: payloadDirectory.appendingPathComponent(old.payloadFile))
        }
    }

    public func clearUnfavorited() throws {
        try checkWritable()
        let favorites = clips.filter(\.isFavorite)
        let removed = clips.filter { !$0.isFavorite }
        try persist(favorites)
        clips = favorites
        for clip in removed {
            try? FileManager.default.removeItem(at: payloadDirectory.appendingPathComponent(clip.payloadFile))
        }
    }

    /// A clip removed from history whose payload is kept until `purge`, so it can be restored.
    public struct DeletedClip {
        /// Unique per deletion, so timers and undo never act on a different deletion of the same clip.
        public let token = UUID()
        public let clip: ClipRecord
        fileprivate let index: Int
    }

    /// Removes a clip from history but keeps its payload file for `restore`.
    /// Call `purge` once the undo window has passed.
    /// Returns nil when the clip is no longer in history (nothing was removed).
    public func softDelete(_ clip: ClipRecord) throws -> DeletedClip? {
        try checkWritable()
        guard let index = clips.firstIndex(where: { $0.id == clip.id }) else { return nil }
        var updated = clips
        let removed = updated.remove(at: index)
        try persist(updated)
        clips = updated
        return DeletedClip(clip: removed, index: index)
    }

    /// Puts a soft-deleted clip back where it was. Returns false when a newer copy of the
    /// same content already exists (the restored payload is discarded instead).
    @discardableResult
    public func restore(_ deleted: DeletedClip) throws -> Bool {
        try checkWritable()
        var record = deleted.clip
        // Already back in history (stale or repeated restore): its payload is in use, keep it.
        if clips.contains(where: { $0.id == record.id }) { return true }
        // Purged (or lost) payload: restoring would create an unpasteable entry.
        guard FileManager.default.fileExists(
            atPath: payloadDirectory.appendingPathComponent(record.payloadFile).path) else { return false }
        if clips.contains(where: { $0.kind == record.kind && $0.contentHash == record.contentHash }) {
            try? FileManager.default.removeItem(at: payloadDirectory.appendingPathComponent(record.payloadFile))
            return false
        }
        if record.isFavorite && clips.filter(\.isFavorite).count >= maxFavoriteCount {
            record.isFavorite = false
        }
        var updated = clips
        updated.insert(record, at: min(deleted.index, updated.count))
        let (kept, removed) = retainWithinLimits(updated)
        try persist(kept)
        clips = kept
        for old in removed {
            try? FileManager.default.removeItem(at: payloadDirectory.appendingPathComponent(old.payloadFile))
        }
        return kept.contains(where: { $0.id == record.id })
    }

    /// Permanently removes the payload of a soft-deleted clip.
    public func purge(_ deleted: DeletedClip) {
        guard !clips.contains(where: { $0.id == deleted.clip.id }) else { return }
        try? FileManager.default.removeItem(at: payloadDirectory.appendingPathComponent(deleted.clip.payloadFile))
    }

    public func search(_ query: String, kind: ClipKind? = nil, source: String? = nil,
                       favoritesOnly: Bool = false) -> [ClipRecord] {
        let parsed = SearchQuery(query)
        return clips.filter { clip in
            if favoritesOnly && !clip.isFavorite { return false }
            if let kind, clip.kind != kind { return false }
            if let source, clip.sourceApp != source { return false }
            return parsed.matches(clip)
        }
    }

    /// Removes payload files no index entry points to (left by a crash during an undo window).
    private func sweepOrphanPayloads() {
        guard loadError == nil,
              let files = try? FileManager.default.contentsOfDirectory(atPath: payloadDirectory.path) else { return }
        let referenced = Set(clips.map(\.payloadFile))
        for file in files where Self.isValidPayloadName(file) && !referenced.contains(file) {
            try? FileManager.default.removeItem(at: payloadDirectory.appendingPathComponent(file))
        }
    }

    private func retainWithinLimits(_ records: [ClipRecord]) -> (kept: [ClipRecord], removed: [ClipRecord]) {
        var recentCount = 0
        var kept: [ClipRecord] = []
        var removed: [ClipRecord] = []
        for clip in records {
            if clip.isFavorite {
                kept.append(clip)
            } else if recentCount < maxRecentCount {
                kept.append(clip)
                recentCount += 1
            } else {
                removed.append(clip)
            }
        }
        return (kept, removed)
    }

    private func checkWritable() throws {
        if let loadError { throw KoppyStorageError.readOnly(loadError) }
    }

    private static func isValidPayloadName(_ name: String) -> Bool {
        guard name.hasSuffix(".payload") else { return false }
        let stem = String(name.dropLast(".payload".count))
        return stem.count == 36 && UUID(uuidString: stem) != nil
    }

    private func contentHash(kind: ClipKind, data: Data) -> String {
        var input = Data(kind.rawValue.utf8)
        input.append(data)
        return SHA256.hash(data: input).map { String(format: "%02x", $0) }.joined()
    }

    private func protectedHash(kind: ClipKind, data: Data) throws -> String {
        var input = Data(kind.rawValue.utf8)
        input.append(data)
        return HMAC<SHA256>.authenticationCode(for: input, using: try keyProvider())
            .map { String(format: "%02x", $0) }.joined()
    }

    private func seal(_ data: Data) throws -> Data {
        let box = try AES.GCM.seal(data, using: keyProvider())
        guard let combined = box.combined else { throw KoppyStorageError.invalidSecret }
        return combined
    }

    private func open(_ data: Data) throws -> Data {
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: keyProvider())
        } catch {
            throw KoppyStorageError.invalidSecret
        }
    }

    private func persist(_ updated: [ClipRecord]) throws {
        let bytes = try JSONEncoder().encode(updated)
        try writePrivate(bytes, to: indexURL)
    }

    private func writePrivate(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                              ofItemAtPath: url.path)
    }
}
