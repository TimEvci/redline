import Foundation

struct SavedReview: Codable, Identifiable, Equatable, Sendable {
    enum Status: String, Codable, Sendable { case draft, checking, sent }
    let id: UUID
    let title: String
    let modified: Date
    let destination: String?
    let environment: String?
    let thread: String?
    let source: T3ReviewSource?
    let nonce: String
    let status: Status
    let words: [String]
    let ink: Data
    let record: Data
}

struct ReviewFiles: Sendable {
    let root: URL

    private func url(_ id: UUID, _ ext: String) -> URL {
        root.appendingPathComponent(id.uuidString).appendingPathExtension(ext)
    }

    func save(_ entry: SavedReview, image: () throws -> Data) throws {
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        var directory = root
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        let original = url(entry.id, "png")
        if !files.fileExists(atPath: original.path) {
            try image().write(to: original, options: [.atomic, .completeFileProtection])
        }
        try PropertyListEncoder().encode(entry).write(to: url(entry.id, "review"), options: [.atomic, .completeFileProtection])
    }

    func list() throws -> [SavedReview] {
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "review" }
            .compactMap { path -> SavedReview? in
                guard let entry = try? PropertyListDecoder().decode(SavedReview.self, from: Data(contentsOf: path)),
                      entry.id.uuidString == path.deletingPathExtension().lastPathComponent else { return nil }
                return entry
            }
            .sorted { $0.modified > $1.modified }
    }

    func image(_ id: UUID) throws -> Data { try Data(contentsOf: url(id, "png")) }

    func remove(_ id: UUID) throws {
        for ext in ["review", "png"] {
            let file = url(id, ext)
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        }
    }
}
