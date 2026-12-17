import Foundation

/// Reads, restores and permanently deletes items in your Trash (~/.Trash).
///
/// Where an item came from is read from two places:
///  1. Mantos's own record of everything it moved to the Trash.
///  2. Finder's "Put Back" record, kept in the Trash's hidden .DS_Store file.
enum TrashStore {
    static let fm = FileManager.default
    static var trash: URL { fm.homeDirectoryForCurrentUser.appendingPathComponent(".Trash") }
    private static let recordKey = "trashedOrigins"   // trashed path -> original path

    struct Item: Identifiable, Hashable {
        let url: URL
        let original: URL?
        let trashedAt: Date?
        var id: URL { url }
        var name: String { url.lastPathComponent }
    }

    enum ListResult {
        case items([Item])
        case needsAccess   // macOS needs Full Disk Access to show the Trash
    }

    // MARK: Listing

    static func list() -> ListResult {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey]
        let urls: [URL]
        do {
            urls = try fm.contentsOfDirectory(at: trash, includingPropertiesForKeys: keys, options: [])
        } catch {
            return .needsAccess
        }
        let origins = originalLocations()
        let items = urls.filter { $0.lastPathComponent != ".DS_Store" && $0.lastPathComponent != ".localized" }
            .map { url in
                Item(url: url, original: origins[url.lastPathComponent],
                     trashedAt: (try? url.resourceValues(forKeys: Set(keys)))?.addedToDirectoryDate)
            }
            .sorted { ($0.trashedAt ?? .distantPast) > ($1.trashedAt ?? .distantPast) }
        return .items(items)
    }

    /// Trashed name -> where it came from.
    static func originalLocations() -> [String: URL] {
        var result = finderPutBack()
        for (trashed, original) in UserDefaults.standard.dictionary(forKey: recordKey) as? [String: String] ?? [:] {
            let name = URL(fileURLWithPath: trashed).lastPathComponent
            if fm.fileExists(atPath: trashed) { result[name] = URL(fileURLWithPath: original) }
        }
        return result
    }

    /// Called by the cleaner whenever Mantos moves something to the Trash.
    static func remember(trashed: URL?, original: URL) {
        guard let trashed else { return }
        var map = UserDefaults.standard.dictionary(forKey: recordKey) as? [String: String] ?? [:]
        map[trashed.path] = original.path
        // Forget entries whose item is no longer in the Trash.
        map = map.filter { fm.fileExists(atPath: $0.key) }
        UserDefaults.standard.set(map, forKey: recordKey)
    }

    /// Finder's Put Back records: in ~/.Trash/.DS_Store, each trashed item has a
    /// "ptbL" entry (original folder, relative to the disk) and a "ptbN" entry
    /// (original name). Each record is: name length, UTF-16 name, 4-byte code,
    /// "ustr", value length, UTF-16 value.
    static func finderPutBack() -> [String: URL] {
        guard let data = try? Data(contentsOf: trash.appendingPathComponent(".DS_Store")) else { return [:] }
        return parsePutBack(data)
    }

    static func parsePutBack(_ data: Data) -> [String: URL] {
        let b = [UInt8](data)
        func u32(_ i: Int) -> Int {
            guard i >= 0, i + 4 <= b.count else { return -1 }
            return Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3])
        }
        func utf16(_ i: Int, _ n: Int) -> String? {
            guard i >= 0, n > 0, n < 4096, i + 2 * n <= b.count else { return nil }
            let units = (0..<n).map { UInt16(b[i + 2 * $0]) << 8 | UInt16(b[i + 2 * $0 + 1]) }
            return String(utf16CodeUnits: units, count: n)
        }
        let ustr: [UInt8] = Array("ustr".utf8)
        var folders: [String: String] = [:], names: [String: String] = [:]
        var i = 4
        while i + 12 <= b.count {
            let isPtb = b[i] == 0x70 && b[i + 1] == 0x74 && b[i + 2] == 0x62 && (b[i + 3] == 0x4C || b[i + 3] == 0x4E)
            guard isPtb, Array(b[i + 4 ..< i + 8]) == ustr, let value = utf16(i + 12, u32(i + 8)) else { i += 1; continue }
            // The item's name sits just before the code, preceded by its length.
            var name: String?
            for len in 1...min(1024, max((i - 4) / 2, 1)) where u32(i - 2 * len - 4) == len {
                name = utf16(i - 2 * len, len)
                break
            }
            if let name {
                if b[i + 3] == 0x4C { folders[name] = value } else { names[name] = value }
            }
            i += 12 + 2 * u32(i + 8)
        }
        var result: [String: URL] = [:]
        for (trashedName, folder) in folders {
            let originalName = names[trashedName] ?? trashedName
            var path = "/" + folder + (folder.hasSuffix("/") || folder.isEmpty ? "" : "/") + originalName
            // Finder records paths on the data volume ("/System/Volumes/Data/Users/…");
            // the same folders are reachable at their usual place ("/Users/…").
            let dataVolume = "/System/Volumes/Data"
            if path.hasPrefix(dataVolume + "/") { path = String(path.dropFirst(dataVolume.count)) }
            result[trashedName] = URL(fileURLWithPath: path)
        }
        return result
    }

    // MARK: Actions

    /// Only things directly inside ~/.Trash.
    static func isInTrash(_ url: URL) -> Bool {
        url.standardizedFileURL.deletingLastPathComponent().path == trash.standardizedFileURL.path
    }

    /// Moves an item back to where it came from. If something with that name is
    /// already there, the restored item gets " (restored)" added to its name.
    static func restore(_ item: Item) throws -> URL {
        guard isInTrash(item.url) else { throw TrashError("Not in the Trash") }
        guard let original = item.original else { throw TrashError("Original location unknown. Drag it out in Finder instead.") }
        let folder = original.deletingLastPathComponent()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var destination = original
        if fm.fileExists(atPath: destination.path) {
            let ext = original.pathExtension
            let base = original.deletingPathExtension().lastPathComponent + " (restored)"
            destination = folder.appendingPathComponent(ext.isEmpty ? base : base + "." + ext)
        }
        try fm.moveItem(at: item.url, to: destination)
        return destination
    }

    static func deletePermanently(_ url: URL) throws {
        guard isInTrash(url) else { throw TrashError("Not in the Trash") }
        do {
            try fm.removeItem(at: url)
        } catch {
            // Folders can be partly deleted when one file is held by a background service.
            if fm.fileExists(atPath: url.path) {
                throw TrashError("Still in use by something (often Spotlight indexing it). Try again in a few minutes or after a restart.")
            }
        }
    }

    struct TrashError: LocalizedError {
        let message: String
        init(_ m: String) { message = m }
        var errorDescription: String? { message }
    }
}
