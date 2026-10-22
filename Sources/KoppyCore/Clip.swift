import Foundation

public enum ClipKind: String, Codable, CaseIterable, Identifiable {
    case text, link, image, files

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .text: return "Text"
        case .link: return "Links"
        case .image: return "Images"
        case .files: return "Files"
        }
    }
}

public struct ClipRecord: Identifiable, Codable, Equatable {
    public let id: UUID
    public var kind: ClipKind
    public var createdAt: Date
    public var sourceApp: String
    public var sourceBundleID: String?
    public var preview: String
    public var contentHash: String
    public var payloadFile: String
    public var isSensitive: Bool
    public var isFavorite: Bool

    public init(id: UUID, kind: ClipKind, createdAt: Date, sourceApp: String,
                sourceBundleID: String?, preview: String, contentHash: String,
                payloadFile: String, isSensitive: Bool, isFavorite: Bool = false) {
        self.id = id
        self.kind = kind
        self.createdAt = createdAt
        self.sourceApp = sourceApp
        self.sourceBundleID = sourceBundleID
        self.preview = preview
        self.contentHash = contentHash
        self.payloadFile = payloadFile
        self.isSensitive = isSensitive
        self.isFavorite = isFavorite
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, createdAt, sourceApp, sourceBundleID, preview
        case contentHash, payloadFile, isSensitive, isFavorite
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        kind = try values.decode(ClipKind.self, forKey: .kind)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        sourceApp = try values.decode(String.self, forKey: .sourceApp)
        sourceBundleID = try values.decodeIfPresent(String.self, forKey: .sourceBundleID)
        preview = try values.decode(String.self, forKey: .preview)
        contentHash = try values.decode(String.self, forKey: .contentHash)
        payloadFile = try values.decode(String.self, forKey: .payloadFile)
        isSensitive = try values.decode(Bool.self, forKey: .isSensitive)
        isFavorite = try values.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
    }
}

public struct ClipDraft {
    public let kind: ClipKind
    public let data: Data
    public let preview: String
    public let sourceApp: String
    public let sourceBundleID: String?
    public let isSensitive: Bool

    public init(kind: ClipKind, data: Data, preview: String, sourceApp: String,
                sourceBundleID: String?, isSensitive: Bool) {
        self.kind = kind
        self.data = data
        self.preview = preview
        self.sourceApp = sourceApp
        self.sourceBundleID = sourceBundleID
        self.isSensitive = isSensitive
    }
}

public enum KoppyStorageError: LocalizedError {
    case readOnly(String)
    case missingPayload
    case keychain(OSStatus)
    case invalidSecret
    case invalidIndex
    case favoriteLimitReached

    public var errorDescription: String? {
        switch self {
        case .readOnly(let message): return "History is read-only: \(message)"
        case .missingPayload: return "This clip's saved content is missing."
        case .keychain(let code): return "The local encryption key is unavailable (\(code))."
        case .invalidSecret: return "This encrypted clip could not be opened."
        case .invalidIndex: return "The history index contains an invalid payload reference."
        case .favoriteLimitReached: return "You can save up to 50 favorites. Remove a star before adding another."
        }
    }
}
