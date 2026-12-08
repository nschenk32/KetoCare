import Foundation

/// Attachments (photos, PDFs) stay ONLY on this phone: they are not synced, shared or put in iCloud
/// device backups. Files are stored under Application Support with full file protection (unreadable
/// while the phone is locked) and grouped by the id of the record they belong to.
enum AttachmentStore {
    struct Attachment: Identifiable, Hashable {
        let url: URL
        var id: String { url.path }
        var name: String { url.lastPathComponent }
        var isImage: Bool { ["jpg", "jpeg", "png", "heic", "gif"].contains(url.pathExtension.lowercased()) }
        var date: Date? { (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate }
    }

    private static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var url = base.appendingPathComponent("Attachments", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                     attributes: [.protectionKey: FileProtectionType.complete])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
        return url
    }

    private static func folder(for owner: UUID) -> URL {
        root.appendingPathComponent(owner.uuidString, isDirectory: true)
    }

    static func list(for owner: UUID?) -> [Attachment] {
        guard let owner else { return [] }
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder(for: owner), includingPropertiesForKeys: [.creationDateKey])) ?? []
        return urls.map(Attachment.init).sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    @discardableResult
    static func add(data: Data, fileExtension: String, owner: UUID) throws -> Attachment {
        let dir = folder(for: owner)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        let url = dir.appendingPathComponent("\(stamp)-\(UUID().uuidString.prefix(4)).\(fileExtension)")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return Attachment(url: url)
    }

    @discardableResult
    static func addFile(at source: URL, owner: UUID) throws -> Attachment {
        let ok = source.startAccessingSecurityScopedResource()
        defer { if ok { source.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: source)
        return try add(data: data, fileExtension: source.pathExtension.isEmpty ? "dat" : source.pathExtension, owner: owner)
    }

    static func delete(_ a: Attachment) { try? FileManager.default.removeItem(at: a.url) }

    /// Removes attachments whose record no longer exists (call occasionally with all live ids).
    static func prune(keeping ids: Set<UUID>) {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for d in dirs where UUID(uuidString: d.lastPathComponent).map({ !ids.contains($0) }) ?? false {
            try? FileManager.default.removeItem(at: d)
        }
    }
}
