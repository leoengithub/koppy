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

    public init(id: UUID, kind: ClipKind, createdAt: Date, sourceApp: String,
                sourceBundleID: String?, preview: String, contentHash: String,
                payloadFile: String, isSensitive: Bool) {
        self.id = id
        self.kind = kind
        self.createdAt = createdAt
        self.sourceApp = sourceApp
        self.sourceBundleID = sourceBundleID
        self.preview = preview
        self.contentHash = contentHash
        self.payloadFile = payloadFile
        self.isSensitive = isSensitive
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

    public var errorDescription: String? {
        switch self {
        case .readOnly(let message): return "History is read-only: \(message)"
        case .missingPayload: return "This clip's saved content is missing."
        case .keychain(let code): return "The local encryption key is unavailable (\(code))."
        case .invalidSecret: return "This encrypted clip could not be opened."
        case .invalidIndex: return "The history index contains an invalid payload reference."
        }
    }
}
