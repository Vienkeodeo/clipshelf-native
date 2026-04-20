import Foundation

enum ClipEntryType: String, Codable, CaseIterable, Identifiable {
    case text
    case image
    case screenshot

    var id: String { rawValue }

    var label: String {
        switch self {
        case .text: "Văn bản"
        case .image: "Ảnh"
        case .screenshot: "Ảnh chụp"
        }
    }
}

struct ClipEntry: Identifiable, Codable, Equatable {
    let id: UUID
    let type: ClipEntryType
    var title: String
    var text: String
    var imageFileName: String?
    let createdAt: Date
    let fingerprint: String
    var sourceAppName: String?
    var sourceBundleID: String?
    var deletedAt: Date?

    init(
        id: UUID = UUID(),
        type: ClipEntryType,
        title: String,
        text: String = "",
        imageFileName: String? = nil,
        createdAt: Date = .now,
        fingerprint: String,
        sourceAppName: String? = nil,
        sourceBundleID: String? = nil,
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.type = type
        self.title = title
        self.text = text
        self.imageFileName = imageFileName
        self.createdAt = createdAt
        self.fingerprint = fingerprint
        self.sourceAppName = sourceAppName
        self.sourceBundleID = sourceBundleID
        self.deletedAt = deletedAt
    }
}
