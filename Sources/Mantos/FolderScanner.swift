import Foundation

/// Scans folders the user adds (for example a Projects folder) for:
///  • rebuildable project files: dependencies and build caches tools recreate on demand
///  • large files
/// Nothing found here is selected automatically, and cleaning always uses the Trash.
enum FolderScanner {
    static let foldersKey = "customFolders"
    private static let fm = FileManager.default

    /// The folders the user added, as saved in preferences.
    static var addedFolders: [URL] {
        (UserDefaults.standard.stringArray(forKey: foldersKey) ?? []).map { URL(fileURLWithPath: $0) }
    }

    /// Folder names that are always safe to remove, with how they come back.
    private static let rebuildable: [String: String] = [
        "node_modules":   "Restore with npm, yarn or pnpm install",
        "Pods":           "Restore with pod install",
        ".gradle":        "Rebuilt by Gradle",
        "DerivedData":    "Rebuilt by Xcode",
        "__pycache__":    "Rebuilt by Python automatically",
        ".pytest_cache":  "Rebuilt by pytest automatically",
        ".mypy_cache":    "Rebuilt by mypy automatically",
        ".ruff_cache":    "Rebuilt by ruff automatically",
        ".next":          "Rebuilt by Next.js on the next build",
        ".nuxt":          "Rebuilt by Nuxt on the next build",
        ".parcel-cache":  "Rebuilt by Parcel automatically",
        ".turbo":         "Rebuilt by Turborepo automatically",
        ".angular":       "Rebuilt by Angular CLI automatically",
        ".dart_tool":     "Restore with flutter pub get",
        ".svelte-kit":    "Rebuilt by SvelteKit on the next build",
        ".expo":          "Rebuilt by Expo automatically",
        ".cxx":           "Rebuilt by the Android NDK build",
    ]

    /// Names that are only rebuildable when a matching project file sits next to them,
    /// because "build" or "target" can be real source folders in other projects.
    private static let conditional: [String: (siblings: [String], hint: String)] = [
        "target": (["Cargo.toml"], "Rebuilt by cargo build"),
        "build":  (["build.gradle", "build.gradle.kts", "pubspec.yaml"], "Rebuilt on the next build"),
        ".build": (["Package.swift"], "Rebuilt by Swift Package Manager"),
        "bin":    (["*.csproj", "*.fsproj"], "Rebuilt by dotnet build"),
        "obj":    (["*.csproj", "*.fsproj"], "Rebuilt by dotnet build / restore"),
    ]

    /// Folders Mantos refuses to add: scanning them could offer things macOS or apps rely on.
    static func refusalReason(for url: URL) -> String? {
        let path = url.standardizedFileURL.path
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL.path
        if path == "/" { return "Mantos doesn't scan the whole disk. Pick a specific folder." }
        let systemPrefixes = ["/System", "/Library", "/Applications", "/usr", "/bin", "/sbin",
                              "/private", "/opt", "/cores", home + "/Library", home + "/Applications"]
        for p in systemPrefixes where path == p || path.hasPrefix(p + "/") {
            return "\(p.replacingOccurrences(of: home, with: "~")) holds files that macOS and your apps need."
        }
        return nil
    }

    static func rebuildHint(for url: URL) -> String? {
        let name = url.lastPathComponent
        if let hint = rebuildable[name] { return hint }
        if let rule = conditional[name] {
            let parent = url.deletingLastPathComponent()
            let siblings = (try? fm.contentsOfDirectory(atPath: parent.path)) ?? []
            let found = rule.siblings.contains { pattern in
                pattern.hasPrefix("*.")
                    ? siblings.contains { $0.hasSuffix(String(pattern.dropFirst())) }
                    : siblings.contains(pattern)
            }
            if found {
                return rule.hint
            }
        }
        return nil
    }

    static func scan(_ root: URL, minimumLargeFile: Int64, running: RunningApps) -> [CleanItem] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey,
                                      .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                      .contentModificationDateKey, .localizedTypeDescriptionKey]
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                    options: [.skipsPackageDescendants],
                                    errorHandler: { _, _ in true }) else { return [] }
        var items: [CleanItem] = []
        while let url = e.nextObject() as? URL {
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true else { continue }
            let name = url.lastPathComponent
            if v.isDirectory == true {
                if let hint = rebuildHint(for: url) {
                    e.skipDescendants()
                    let size = Scanner.allocatedSize(of: url)
                    guard size >= 1_000_000 else { continue } // ignore tiny ones
                    items.append(CleanItem(url: url, category: .projectJunk, size: size,
                                           modified: v.contentModificationDate, kind: hint))
                } else if name.hasPrefix(".") || Protection.largeFileNoGoFolders.contains(name.lowercased()) {
                    e.skipDescendants() // .git, .venv, vendor, Library… hold things projects and apps need
                }
                continue
            }
            guard v.isRegularFile == true, !name.hasPrefix(".") else { continue }
            let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            guard size >= minimumLargeFile else { continue }
            items.append(CleanItem(url: url, category: .largeFiles, size: size,
                                   modified: v.contentModificationDate, kind: v.localizedTypeDescription,
                                   locked: Protection.lockReason(for: url, in: .largeFiles, running: running)))
        }
        return items.sorted { $0.size > $1.size }
    }

    static func isInsideAddedFolder(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return addedFolders.contains { path.hasPrefix($0.standardizedFileURL.path + "/") }
    }

    /// Final check before removing something found in an added folder.
    static func isSafeToRemove(_ item: CleanItem) -> Bool {
        guard isInsideAddedFolder(item.url), refusalReason(for: item.url) == nil,
              let v = try? item.url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]),
              v.isSymbolicLink != true else { return false }
        switch item.category {
        case .projectJunk: return v.isDirectory == true && rebuildHint(for: item.url) != nil
        case .largeFiles:  return v.isRegularFile == true
        default:           return false
        }
    }
}
