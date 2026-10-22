import CryptoKit
import Foundation
import KoppyCore

enum CheckFailure: Error, CustomStringConvertible {
    case failed(String)
    var description: String {
        switch self { case .failed(let message): message }
    }
}

func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CheckFailure.failed(message) }
}

func makeStore() -> (HistoryStore, URL) {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("KoppyChecks-\(UUID().uuidString)", isDirectory: true)
    let key = SymmetricKey(data: Data(repeating: 0x53, count: 32))
    return (HistoryStore(directory: directory, keyProvider: { key }), directory)
}

func draft(_ text: String, sensitive: Bool = false, app: String = "Test App") -> ClipDraft {
    ClipDraft(kind: .text, data: Data(text.utf8), preview: text,
              sourceApp: app, sourceBundleID: "test.app", isSensitive: sensitive)
}

func checkEncryptedRoundTrip() throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    let secret = "very-private-value-7429"
    try store.add(draft(secret, sensitive: true))
    guard let clip = store.clips.first else { throw CheckFailure.failed("secret not saved") }
    try store.setFavorite(clip, to: true)
    try check(clip.preview == "Private item", "secret preview was exposed")
    try check(clip.isSensitive, "secret classification was lost")
    try check(store.search(secret).isEmpty, "secret appeared in search")

    let index = try Data(contentsOf: directory.appendingPathComponent("history.json"))
    let payload = try Data(contentsOf: directory.appendingPathComponent("clips/\(clip.payloadFile)"))
    try check(index.range(of: Data(secret.utf8)) == nil, "index exposed secret")
    try check(payload.range(of: Data(secret.utf8)) == nil, "payload exposed secret")
    let plainHash = SHA256.hash(data: Data("text\(secret)".utf8))
        .map { String(format: "%02x", $0) }.joined()
    try check(clip.contentHash != plainHash, "secret hash was not keyed")

    let key = SymmetricKey(data: Data(repeating: 0x53, count: 32))
    let reloaded = HistoryStore(directory: directory, keyProvider: { key })
    guard let saved = reloaded.clips.first else { throw CheckFailure.failed("secret was not reloaded") }
    try check(String(decoding: reloaded.payload(for: saved), as: UTF8.self) == secret,
              "decrypted payload was wrong")
}

func checkDedupAndClear() throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    try store.add(draft("hello"))
    guard let original = store.clips.first else { throw CheckFailure.failed("plain clip not saved") }
    try store.markSensitive(original)
    try check(store.clips.first?.isSensitive == true, "mark sensitive failed")
    try store.add(draft("hello", app: "Another App"))
    try check(store.clips.count == 1, "deduplication failed")
    guard let saved = store.clips.first else { throw CheckFailure.failed("deduplicated clip missing") }
    try check(saved.isSensitive, "deduplication removed sensitive classification")
    try check(String(decoding: store.payload(for: saved), as: UTF8.self) == "hello", "payload changed")
    try check(saved.sourceApp == "Another App", "latest source app missing")
    try store.clearUnfavorited()
    try check(store.clips.isEmpty, "clear left index entries")
    try check(FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("clips").path).isEmpty,
              "clear left payload files")
}

func checkFavorites() throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    try store.add(draft("saved"))
    guard let favorite = store.clips.first else { throw CheckFailure.failed("favorite candidate missing") }
    try store.setFavorite(favorite, to: true)
    try check(store.search("", favoritesOnly: true).count == 1, "favorite filter missed saved clip")

    for index in 0..<501 { try store.add(draft("recent-\(index)")) }
    try check(store.clips.count == 501, "retention did not keep 500 recent clips plus favorite")
    try check(store.clips.contains(where: { $0.preview == "saved" && $0.isFavorite }),
              "favorite was pruned with recent history")
    try check(!store.clips.contains(where: { $0.preview == "recent-0" }),
              "oldest recent clip was not pruned")

    try store.clearUnfavorited()
    try check(store.clips.count == 1 && store.clips[0].isFavorite,
              "clearing recent history removed a favorite")
    let key = SymmetricKey(data: Data(repeating: 0x53, count: 32))
    let reloaded = HistoryStore(directory: directory, keyProvider: { key })
    try check(reloaded.loadError == nil && reloaded.clips.count == 1 && reloaded.clips[0].isFavorite,
              "favorite was not restored after restart")

    for index in 1..<50 {
        try reloaded.add(draft("favorite-\(index)"))
        guard let clip = reloaded.clips.first else { throw CheckFailure.failed("new clip missing") }
        try reloaded.setFavorite(clip, to: true)
    }
    try check(reloaded.clips.filter(\.isFavorite).count == 50, "favorite capacity was not reached")
    try reloaded.add(draft("fifty-first"))
    guard let extra = reloaded.clips.first else { throw CheckFailure.failed("limit candidate missing") }
    do {
        try reloaded.setFavorite(extra, to: true)
        throw CheckFailure.failed("51st favorite was accepted")
    } catch KoppyStorageError.favoriteLimitReached { }
    try check(!reloaded.clips[0].isFavorite, "limit failure changed the clip")
    try reloaded.setFavorite(reloaded.clips[1], to: false)
    try reloaded.setFavorite(extra, to: true)
    try check(reloaded.clips.filter(\.isFavorite).count == 50,
              "favorite slot was not reusable after unstarring")
}

func checkLegacyFavoritesMigration() throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    try store.add(draft("legacy"))
    let indexURL = directory.appendingPathComponent("history.json")
    let bytes = try Data(contentsOf: indexURL)
    guard var index = try JSONSerialization.jsonObject(with: bytes) as? [[String: Any]],
          !index.isEmpty else { throw CheckFailure.failed("legacy fixture missing") }
    index[0].removeValue(forKey: "isFavorite")
    try JSONSerialization.data(withJSONObject: index).write(to: indexURL)
    let key = SymmetricKey(data: Data(repeating: 0x53, count: 32))
    let reloaded = HistoryStore(directory: directory, keyProvider: { key })
    try check(reloaded.loadError == nil && reloaded.clips.count == 1 && !reloaded.clips[0].isFavorite,
              "legacy index did not default to unstarred")
}

func checkCorruptIndexIsReadOnly() throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    _ = store
    let indexURL = directory.appendingPathComponent("history.json")
    let original = Data("not-json".utf8)
    try original.write(to: indexURL)
    let key = SymmetricKey(data: Data(repeating: 0x53, count: 32))
    let damaged = HistoryStore(directory: directory, keyProvider: { key })
    try check(damaged.loadError != nil, "corrupt index was silently ignored")
    do {
        try damaged.add(draft("new"))
        throw CheckFailure.failed("corrupt index was overwritten")
    } catch KoppyStorageError.readOnly { }
    try check(Data(contentsOf: indexURL) == original, "corrupt index was changed")
}

func checkInvalidPayloadPathIsRejected() throws {
    let (_, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    let record = ClipRecord(id: UUID(), kind: .text, createdAt: Date(),
                            sourceApp: "Test App", sourceBundleID: nil, preview: "text",
                            contentHash: "hash", payloadFile: "../../outside.payload",
                            isSensitive: false)
    try JSONEncoder().encode([record]).write(to: directory.appendingPathComponent("history.json"))
    let key = SymmetricKey(data: Data(repeating: 0x53, count: 32))
    let store = HistoryStore(directory: directory, keyProvider: { key })
    try check(store.loadError != nil, "unsafe payload path was accepted")
}

do {
    try checkEncryptedRoundTrip()
    try checkDedupAndClear()
    try checkFavorites()
    try checkLegacyFavoritesMigration()
    try checkCorruptIndexIsReadOnly()
    try checkInvalidPayloadPathIsRejected()
    print("Koppy core checks passed: encryption, masked search, reload, deduplication, favorites, retention, clear, legacy index, invalid-index protection")
} catch {
    fputs("Koppy core check failed: \(error)\n", stderr)
    exit(1)
}
