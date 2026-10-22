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

func record(_ preview: String, at date: Date, kind: ClipKind = .text, app: String = "Test App",
            sensitive: Bool = false) -> ClipRecord {
    let id = UUID()
    return ClipRecord(id: id, kind: kind, createdAt: date, sourceApp: app, sourceBundleID: nil,
                      preview: preview, contentHash: id.uuidString, payloadFile: "\(id.uuidString).payload",
                      isSensitive: sensitive)
}

func checkSectionGrouping() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 1
    let locale = Locale(identifier: "en_US_POSIX")
    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0, _ sec: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: sec))!
    }
    let now = date(2026, 10, 22, 12) // Thursday; week starts Sunday the 18th
    let clips = [
        record("last-year", at: date(2025, 12, 31, 23)),
        record("saturday", at: date(2026, 10, 17, 23, 59, 59)),
        record("sunday", at: date(2026, 10, 18)),
        record("tuesday-late", at: date(2026, 10, 20, 23, 59, 59)),
        record("yesterday-start", at: date(2026, 10, 21)),
        record("yesterday-end", at: date(2026, 10, 21, 23, 59, 59)),
        record("today-start", at: date(2026, 10, 22)),
        record("future", at: date(2026, 10, 23, 8)),
    ]
    let sections = ClipSection.group(clips, now: now, calendar: calendar, locale: locale)
    try check(sections.map(\.id) == ["today", "yesterday", "week", "day-2026-10-17", "day-2025-12-31"],
              "section ids were \(sections.map(\.id))")
    try check(sections.map(\.title).prefix(3) == ["Today", "Yesterday", "Earlier this week"],
              "section titles were \(sections.map(\.title))")
    try check(sections[0].clips.map(\.preview) == ["future", "today-start"], "midnight belongs to Today, newest first")
    try check(sections[1].clips.map(\.preview) == ["yesterday-end", "yesterday-start"], "Yesterday boundaries wrong")
    try check(sections[2].clips.map(\.preview) == ["tuesday-late", "sunday"], "Earlier this week boundaries wrong")
    try check(sections[3].title.contains("Oct") && sections[3].title.contains("17"), "dated heading was \(sections[3].title)")
    try check(sections[4].title.contains("2025"), "other-year heading lacks the year: \(sections[4].title)")
    try check(ClipSection.group([], now: now, calendar: calendar, locale: locale).isEmpty, "empty input made sections")
}

func checkQuickPick() throws {
    let base = Date()
    let clips = (0..<12).map { record("clip-\($0)", at: base.addingTimeInterval(Double(-$0))) }
    try check(QuickPick.clips(from: clips).count == 9, "quick pick was not capped at nine")
    try check(QuickPick.rowNumber(for: clips[0].id, in: clips) == 1, "first row is not 1")
    try check(QuickPick.rowNumber(for: clips[8].id, in: clips) == 9, "ninth row is not 9")
    try check(QuickPick.rowNumber(for: clips[9].id, in: clips) == nil, "tenth row got a number")
    let filtered = Array(clips.dropFirst(5))
    try check(QuickPick.rowNumber(for: filtered[0].id, in: filtered) == 1, "numbers did not follow the visible rows")
}

func checkSearchSyntax() throws {
    let day = Date()
    let link = record("https://example.com/docs", at: day, kind: .link, app: "Safari")
    let note = record("meeting notes", at: day, kind: .text, app: "Notes")
    let image = record("Screenshot", at: day, kind: .image, app: "Safari")
    let code = record("let x = 1", at: day, kind: .text, app: "Visual Studio Code")
    let secret = record("Private item", at: day, kind: .text, app: "1Password", sensitive: true)
    let all = [link, note, image, code, secret]
    func found(_ text: String) -> [String] { all.filter { SearchQuery(text).matches($0) }.map(\.preview) }

    let typed = SearchQuery("type:link docs")
    try check(typed.kind == .link && typed.terms == ["docs"], "type:link not parsed")
    try check(typed.chips.map(\.label) == ["type: link"], "type chip label: \(typed.chips.map(\.label))")
    try check(found("type:link") == [link.preview], "type:link filter")
    try check(found("TYPE:Images") == [image.preview], "type values and keys are case-insensitive")
    try check(found("type:image") == found("type:images"), "image aliases differ")
    try check(found("type:files").isEmpty, "type:files should match nothing here")
    try check(found("app:safari") == [link.preview, image.preview], "app:safari filter")
    try check(found("app:safari type:image") == [image.preview], "type and app did not compose")
    try check(found("app:\"visual studio\"") == [code.preview], "quoted app value")
    try check(found("app:code let") == [code.preview], "app plus free text")
    try check(found("notes meeting") == [note.preview], "free text terms are ANDed")
    try check(found("") == all.map(\.preview), "empty query hides clips")
    try check(found("1password") == [secret.preview], "source app of a private clip is searchable")
    try check(found("private").isEmpty, "private preview matched free text")

    let unknownKey = SearchQuery("foo:bar")
    try check(unknownKey.terms == ["foo:bar"] && unknownKey.kind == nil && unknownKey.chips.isEmpty,
              "unknown key should be free text")
    let unknownValue = SearchQuery("type:banana")
    try check(unknownValue.terms == ["type:banana"] && unknownValue.kind == nil, "unknown type value should be free text")
    let partial = SearchQuery("type:")
    try check(partial.isEmpty, "a key without a value should be ignored while typing")
    try check(SearchQuery("http://x").terms == ["http://x"], "URL colon should stay free text")

    let two = SearchQuery("docs type:link app:Safari")
    try check(two.removing(two.chips[0]) == "docs app:Safari", "removing a chip kept its token")
    try check(two.removing(two.chips[1]) == "docs type:link", "removing the app chip failed")

    // Composes with the chip filter (kind argument): intersection, not override.
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    try store.add(ClipDraft(kind: .link, data: Data("https://a.example".utf8), preview: "https://a.example",
                            sourceApp: "Safari", sourceBundleID: nil, isSensitive: false))
    try store.add(draft("plain", app: "Safari"))
    try check(store.search("app:Safari").count == 2, "store search ignored app:")
    try check(store.search("type:link").count == 1, "store search ignored type:")
    try check(store.search("app:Safari", kind: .text).map(\.preview) == ["plain"], "chip filter and app: did not compose")
    try check(store.search("type:link", kind: .text).isEmpty, "conflicting chip and type: should intersect to nothing")
}

func checkLayeredEscape() throws {
    var expanded = SearchBarState(text: "abc", isVisible: true, isFocused: true)
    try check(expanded.escape(expanded: true) == .clearedText && expanded.text.isEmpty && expanded.isFocused,
              "first Esc should only clear the text")
    try check(expanded.escape(expanded: true) == .blurredSearch && !expanded.isFocused && expanded.isVisible,
              "second Esc should blur but keep the field")
    try check(expanded.escape(expanded: true) == .dismissPanel, "third Esc should dismiss")

    var compact = SearchBarState(text: "abc", isVisible: true, isFocused: true)
    try check(compact.escape(expanded: false) == .clearedText, "compact first Esc clears")
    try check(compact.escape(expanded: false) == .hidSearch && !compact.isVisible && !compact.isFocused,
              "compact second Esc hides the field")
    try check(compact.escape(expanded: false) == .dismissPanel, "compact third Esc dismisses")
    var bare = SearchBarState()
    try check(bare.escape(expanded: false) == .dismissPanel, "Esc with no search dismisses at once")
    var unfocused = SearchBarState(text: "", isVisible: true, isFocused: false)
    try check(unfocused.escape(expanded: true) == .dismissPanel, "expanded Esc with unfocused empty search dismisses")
}

func checkSelectionNavigation() throws {
    func move(_ m: SelectionMove, _ i: Int?, _ sizes: [Int], _ layout: ClipLayout, _ cols: Int = 3) -> Int? {
        SelectionNavigator.move(m, from: i, sectionSizes: sizes, layout: layout, columns: cols)
    }
    try check(move(.down, nil, [], .list) == nil, "empty list selected something")
    try check(move(.down, nil, [3], .list) == 1 && move(.up, 0, [3], .list) == 0 && move(.down, 2, [3], .list) == 2,
              "list navigation left bounds")
    try check(move(.left, 1, [3], .list) == 1, "list ignores left/right")
    try check(move(.down, 99, [3], .list) == 2 && move(.up, -4, [3], .list) == 0, "stale index not clamped")
    // Grid, one section of 7 tiles, 3 columns: rows [0 1 2] [3 4 5] [6]
    try check(move(.right, 2, [7], .grid) == 3 && move(.right, 6, [7], .grid) == 6, "grid right")
    try check(move(.left, 0, [7], .grid) == 0 && move(.left, 3, [7], .grid) == 2, "grid left")
    try check(move(.down, 1, [7], .grid) == 4 && move(.down, 4, [7], .grid) == 6, "grid down into partial row clamps")
    try check(move(.down, 6, [7], .grid) == 6, "grid down from last row stays")
    try check(move(.up, 4, [7], .grid) == 1 && move(.up, 1, [7], .grid) == 1 && move(.up, 6, [7], .grid) == 3,
              "grid up")
    // Two sections: [0 1 2][3 4] then [5 6 7][8]
    try check(move(.down, 4, [5, 4], .grid) == 6, "grid down crosses to the next section's first row")
    try check(move(.up, 7, [5, 4], .grid) == 4, "grid up lands on the previous section's last row")
    try check(move(.up, 5, [5, 4], .grid) == 3, "grid up keeps the column")
    try check(move(.down, 8, [5, 4], .grid) == 8, "grid down at the end stays")
    try check(move(.down, 0, [2, 0, 2], .grid) == 2, "empty sections are skipped")
    try check(move(.down, 0, [3], .grid, 0) == 1, "zero columns should behave as one column")
}

func checkSoftDeleteUndo() throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    let payloads = directory.appendingPathComponent("clips")
    for name in ["one", "two", "three"] { try store.add(draft(name)) }
    let middle = store.clips[1]
    guard let deleted = try store.softDelete(middle) else { throw CheckFailure.failed("soft delete returned nothing") }
    try check(try store.softDelete(middle) == nil, "soft delete of an absent clip returned a stale deletion")
    try check(store.clips.map(\.preview) == ["three", "one"], "soft delete kept the clip visible")
    try check(FileManager.default.fileExists(atPath: payloads.appendingPathComponent(middle.payloadFile).path),
              "soft delete removed the payload too early")
    let index = try JSONDecoder().decode([ClipRecord].self,
                                         from: Data(contentsOf: directory.appendingPathComponent("history.json")))
    try check(index.count == 2 && !index.contains(where: { $0.id == middle.id }), "soft delete was not persisted")
    try check(try store.restore(deleted), "restore failed")
    try check(store.clips.map(\.preview) == ["three", "two", "one"], "restore did not return to the original position")
    try check(String(decoding: store.payload(for: store.clips[1]), as: UTF8.self) == "two", "restored payload changed")

    try check(try store.restore(deleted), "second restore of a present clip should be a no-op success")
    try check(FileManager.default.fileExists(atPath: payloads.appendingPathComponent(middle.payloadFile).path)
              && store.clips.count == 3, "repeated restore removed a payload in use or changed history")

    guard let again = try store.softDelete(store.clips[1]) else { throw CheckFailure.failed("second delete missing") }
    try check(again.token != deleted.token, "deletions of the same clip share a token")
    store.purge(again)
    try check(try store.restore(again) == false && store.clips.count == 2,
              "a purged deletion was restored")
    try check(!FileManager.default.fileExists(atPath: payloads.appendingPathComponent(again.clip.payloadFile).path),
              "purge kept the payload")

    // A crash during the undo window leaves an orphan payload; the next launch removes it.
    guard let crashed = try store.softDelete(store.clips[0]) else { throw CheckFailure.failed("crash fixture missing") }
    let orphan = payloads.appendingPathComponent(crashed.clip.payloadFile)
    try check(FileManager.default.fileExists(atPath: orphan.path), "orphan fixture missing")
    _ = HistoryStore(directory: directory, keyProvider: { SymmetricKey(data: Data(repeating: 0x53, count: 32)) })
    try check(!FileManager.default.fileExists(atPath: orphan.path), "orphan payload survived a restart")
}

func checkRestoreEdgeCases() throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    try store.add(draft("dup"))
    guard let deleted = try store.softDelete(store.clips[0]) else { throw CheckFailure.failed("dup fixture missing") }
    try store.add(draft("dup"))
    try check(try store.restore(deleted) == false, "restore duplicated existing content")
    try check(store.clips.count == 1, "duplicate restore changed history")

    try store.clearUnfavorited()
    try store.add(draft("star"))
    try store.setFavorite(store.clips[0], to: true)
    guard let favorite = try store.softDelete(store.clips[0]) else { throw CheckFailure.failed("favorite fixture missing") }
    for index in 0..<50 {
        try store.add(draft("fav-\(index)"))
        try store.setFavorite(store.clips[0], to: true)
    }
    try check(try store.restore(favorite), "favorite restore failed")
    try check(store.clips.filter(\.isFavorite).count == 50, "restoring a favorite exceeded the 50 favorite cap")
    try check(store.clips.contains(where: { $0.preview == "star" && !$0.isFavorite }),
              "restored favorite at the cap should come back as a normal clip")
}

do {
    try checkEncryptedRoundTrip()
    try checkDedupAndClear()
    try checkFavorites()
    try checkLegacyFavoritesMigration()
    try checkCorruptIndexIsReadOnly()
    try checkInvalidPayloadPathIsRejected()
    try checkSectionGrouping()
    try checkQuickPick()
    try checkSearchSyntax()
    try checkLayeredEscape()
    try checkSelectionNavigation()
    try checkSoftDeleteUndo()
    try checkRestoreEdgeCases()
    print("Koppy core checks passed: encryption, masked search, reload, deduplication, favorites, retention, clear, legacy index, invalid-index protection, day sections, quick-pick numbering, search syntax, layered Esc, arrow navigation, delete undo")
} catch {
    fputs("Koppy core check failed: \(error)\n", stderr)
    exit(1)
}
