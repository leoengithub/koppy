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
    try store.clear()
    try check(store.clips.isEmpty, "clear left index entries")
    try check(FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("clips").path).isEmpty,
              "clear left payload files")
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
    try checkCorruptIndexIsReadOnly()
    try checkInvalidPayloadPathIsRejected()
    print("Koppy core checks passed: encryption, masked search, reload, deduplication, clear, invalid-index protection")
} catch {
    fputs("Koppy core check failed: \(error)\n", stderr)
    exit(1)
}
