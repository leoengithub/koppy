import Foundation

/// A `type:` or `app:` token recognised in the search text, for hint chips.
public struct SearchChip: Identifiable, Equatable {
    public enum Key: String { case type, app }

    public let key: Key
    public let value: String
    /// The token exactly as typed, used to remove it from the search text.
    public let raw: String
    public var id: String { raw }
    public var label: String { "\(key.rawValue): \(value)" }
}

/// Parsed search text: `type:link|text|image|files`, `app:Safari` (quote values
/// with spaces: `app:"Visual Studio Code"`), plus free text. Unknown keys or
/// values stay free text; a known key with no value yet is ignored.
public struct SearchQuery: Equatable {
    public var kind: ClipKind?
    public var app: String?
    /// Free-text terms; every term must match.
    public var terms: [String]
    public var chips: [SearchChip]

    private var tokens: [Token]

    private struct Token: Equatable {
        let raw: String
        let chip: SearchChip?
    }

    public var isEmpty: Bool { kind == nil && app == nil && terms.isEmpty }

    public init(_ text: String = "") {
        var kind: ClipKind?
        var app: String?
        var terms: [String] = []
        var chips: [SearchChip] = []
        var tokens: [Token] = []

        for raw in Self.split(text) {
            var chip: SearchChip?
            if let colon = raw.firstIndex(of: ":") {
                let name = raw[..<colon].lowercased()
                var value = String(raw[raw.index(after: colon)...])
                if value.hasPrefix("\"") {
                    value.removeFirst()
                    if value.hasSuffix("\"") { value.removeLast() }
                }
                switch name {
                case "type":
                    if value.isEmpty { tokens.append(Token(raw: raw, chip: nil)); continue }
                    if let parsed = Self.kind(named: value) {
                        kind = parsed
                        chip = SearchChip(key: .type, value: parsed.rawValue, raw: raw)
                    }
                case "app":
                    if value.isEmpty { tokens.append(Token(raw: raw, chip: nil)); continue }
                    app = value
                    chip = SearchChip(key: .app, value: value, raw: raw)
                default: break
                }
            }
            if let chip {
                chips.append(chip)
            } else {
                var term = raw
                if term.hasPrefix("\"") {
                    term.removeFirst()
                    if term.hasSuffix("\"") { term.removeLast() }
                }
                if !term.isEmpty { terms.append(term) }
            }
            tokens.append(Token(raw: raw, chip: chip))
        }
        self.kind = kind
        self.app = app
        self.terms = terms
        self.chips = chips
        self.tokens = tokens
    }

    /// The search text with one chip's token dropped.
    public func removing(_ chip: SearchChip) -> String {
        var dropped = false
        return tokens.filter { token in
            if !dropped, token.chip == chip { dropped = true; return false }
            return true
        }.map(\.raw).joined(separator: " ")
    }

    public func matches(_ clip: ClipRecord) -> Bool {
        if let kind, clip.kind != kind { return false }
        if let app, !clip.sourceApp.localizedCaseInsensitiveContains(app) { return false }
        return terms.allSatisfy { term in
            clip.sourceApp.localizedCaseInsensitiveContains(term)
                || (!clip.isSensitive && clip.preview.localizedCaseInsensitiveContains(term))
        }
    }

    private static func kind(named name: String) -> ClipKind? {
        switch name.lowercased() {
        case "text": return .text
        case "link", "links", "url", "urls": return .link
        case "image", "images", "img", "photo": return .image
        case "file", "files": return .files
        default: return nil
        }
    }

    /// Whitespace split that keeps double-quoted runs together (quotes kept in the token).
    private static func split(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quoted = false
        for character in text {
            if character == "\"" { quoted.toggle(); current.append(character) }
            else if character.isWhitespace && !quoted {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else { current.append(character) }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}
