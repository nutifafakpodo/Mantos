import Foundation

/// Finds clutter on disk and measures it. Everything here is read-only.
enum Scanner {
    static let fm = FileManager.default
    static var home: URL { fm.homeDirectoryForCurrentUser }
    static var tempDir: URL { URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath() }

    private static let sizeKeys: Set<URLResourceKey> = [
        .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey,
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey,
    ]

    /// Folders Mantos is ever allowed to remove things from. Cleaning refuses
    /// anything that is not strictly inside one of these.
    static var allowedRoots: [URL] {
        var roots = CategoryID.standard.flatMap(rootFolders(for:))
        roots.append(tempDir)
        return roots.map { $0.standardizedFileURL }
    }

    static func rootFolders(for category: CategoryID) -> [URL] {
        let lib = home.appendingPathComponent("Library")
        switch category {
        case .userCaches:
            return [lib.appendingPathComponent("Caches")]
        case .logs:
            return [lib.appendingPathComponent("Logs")]
        case .tempFiles:
            return [tempDir]
        case .xcode:
            let dev = lib.appendingPathComponent("Developer")
            return [
                dev.appendingPathComponent("Xcode/DerivedData"),
                dev.appendingPathComponent("Xcode/iOS DeviceSupport"),
                dev.appendingPathComponent("Xcode/watchOS DeviceSupport"),
                dev.appendingPathComponent("Xcode/tvOS DeviceSupport"),
                dev.appendingPathComponent("CoreSimulator/Caches"),
            ]
        case .devCaches:
            return [
                home.appendingPathComponent(".npm/_cacache"),
                home.appendingPathComponent(".npm/_npx"),
                home.appendingPathComponent(".nuget/packages"),
                home.appendingPathComponent(".bun/install/cache"),
                home.appendingPathComponent(".pub-cache/hosted"),
                home.appendingPathComponent(".gradle/wrapper/dists"),
                home.appendingPathComponent(".yarn/berry/cache"),
                lib.appendingPathComponent("pnpm/store"),
                home.appendingPathComponent(".gradle/caches"),
                home.appendingPathComponent(".cargo/registry/cache"),
                home.appendingPathComponent(".cocoapods/repos"),
            ]
        case .installers:
            return [home.appendingPathComponent("Downloads")]
        case .largeFiles, .projectJunk, .simulators:
            return [] // Scanned separately; never an "allowed root" for whole-folder cleaning.
        }
    }

    /// The individual things in a category the user can pick from.
    static func candidates(for category: CategoryID) -> [URL] {
        let ownBundle = Bundle.main.bundleIdentifier ?? "app.mantos.Mantos"
        switch category {
        case .userCaches:
            return rootFolders(for: category).flatMap(children(of:))
                .filter { $0.lastPathComponent != ownBundle } + appDataCaches()
        case .logs, .xcode:
            return rootFolders(for: category).flatMap(children(of:))
        case .tempFiles:
            // Only leftovers untouched for 3 days: anything newer may still be in use.
            let cutoff = Date().addingTimeInterval(-3 * 24 * 60 * 60)
            return children(of: tempDir).filter { url in
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                return (date ?? .distantPast) < cutoff
            }
        case .devCaches:
            // Each cache folder is one item.
            return rootFolders(for: category).filter { fm.fileExists(atPath: $0.path) }
        case .largeFiles, .projectJunk, .simulators:
            return []
        case .installers:
            let exts: Set<String> = ["dmg", "pkg", "mpkg", "xip", "iso"]
            return children(of: rootFolders(for: category)[0])
                .filter { exts.contains($0.pathExtension.lowercased()) }
        }
    }

    static func children(of folder: URL) -> [URL] {
        (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(sizeKeys), options: []))?
            .filter { $0.lastPathComponent != ".DS_Store" } ?? []
    }

    /// Bytes on disk used by a file or folder (not following symlinks).
    static func allocatedSize(of url: URL) -> Int64 {
        guard let rv = try? url.resourceValues(forKeys: sizeKeys) else { return 0 }
        if rv.isSymbolicLink == true { return 0 }
        if rv.isDirectory != true {
            return Int64(rv.totalFileAllocatedSize ?? rv.fileAllocatedSize ?? 0)
        }
        var total: Int64 = 0
        let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: Array(sizeKeys), options: [],
                                       errorHandler: { _, _ in true })
        while let file = enumerator?.nextObject() as? URL {
            guard let v = try? file.resourceValues(forKeys: sizeKeys), v.isRegularFile == true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }

    static func scan(_ category: CategoryID, running: RunningApps) async -> [CleanItem] {
        if category == .largeFiles { return largeFiles(minimumBytes: largeFileThreshold, running: running) }
        if category == .simulators { return DevTools.scan() }
        let urls = candidates(for: category)
        return await withTaskGroup(of: CleanItem?.self) { group in
            for url in urls {
                group.addTask {
                    let size = allocatedSize(of: url)
                    guard size > 0 else { return nil }
                    let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    return CleanItem(url: url, category: category, size: size, modified: date,
                                     locked: Protection.lockReason(for: url, in: category, running: running))
                }
            }
            var items: [CleanItem] = []
            for await item in group { if let item { items.append(item) } }
            return items.sorted { $0.size > $1.size }
        }
    }

    /// Large files: only a regular file (never a folder or link) inside the home folder.
    static func isSafeToRemove(_ item: CleanItem) -> Bool {
        if item.category == .projectJunk { return FolderScanner.isSafeToRemove(item) }
        if item.category == .simulators { return DevTools.lockReason(for: item) == nil }
        if item.category == .largeFiles, FolderScanner.isInsideAddedFolder(item.url) {
            return FolderScanner.isSafeToRemove(item)
        }
        guard item.category == .largeFiles else { return isSafeToRemove(item.url) }
        let path = item.url.standardizedFileURL.path
        let homePath = home.standardizedFileURL.path + "/"
        let v = try? item.url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return path.hasPrefix(homePath) && v?.isRegularFile == true && v?.isSymbolicLink != true
    }

    // MARK: Caches inside app data (Electron/Chromium apps like VS Code, Cursor, Slack)

    static var appSupport: URL { home.appendingPathComponent("Library/Application Support") }

    /// Cache folder names Chromium-based apps rebuild on their own.
    static let appDataCacheNames: Set<String> = [
        "Cache", "Code Cache", "GPUCache", "CachedData", "CachedExtensionVSIXs",
        "DawnGraphiteCache", "DawnWebGPUCache", "ShaderCache", "GrShaderCache",
    ]

    /// Only apps that look like Chromium/Electron apps (they have "Code Cache" or "GPUCache").
    static func appDataCaches() -> [URL] {
        children(of: appSupport).filter { !Protection.isAppleOwned($0.lastPathComponent) }.flatMap { app -> [URL] in
            let kids = children(of: app)
            let names = Set(kids.map(\.lastPathComponent))
            guard names.contains("Code Cache") || names.contains("GPUCache") else { return [] }
            return kids.filter { appDataCacheNames.contains($0.lastPathComponent) }
        }
    }

    /// ~/Library/Application Support/<App>/<known cache folder>
    static func isAppDataCache(_ url: URL) -> Bool {
        let u = url.standardizedFileURL
        return appDataCacheNames.contains(u.lastPathComponent)
            && u.deletingLastPathComponent().deletingLastPathComponent().path == appSupport.standardizedFileURL.path
    }

    /// True only for paths strictly inside one of the allowed roots.
    static func isSafeToRemove(_ url: URL) -> Bool {
        if isAppDataCache(url) { return true }
        let path = url.standardizedFileURL.path
        return allowedRoots.contains { root in
            let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
            return path.hasPrefix(rootPath) && path.count > rootPath.count
        } || CategoryID.devCaches.rootFoldersContain(url)
    }
}

// MARK: - Large files

extension Scanner {
    static let thresholdKey = "largeFileThresholdMB"

    static var largeFileThreshold: Int64 {
        let mb = UserDefaults.standard.integer(forKey: thresholdKey)
        return Int64(mb > 0 ? mb : 500) * 1_000_000
    }

    /// Folders not worth descending into: already covered elsewhere, or system-managed.
    private static var largeFileSkips: [String] {
        let lib = home.appendingPathComponent("Library")
        return [
            home.appendingPathComponent(".Trash"),
            lib.appendingPathComponent("Caches"),
            lib.appendingPathComponent("Logs"),
            lib.appendingPathComponent("Developer/Xcode/DerivedData"),
            lib.appendingPathComponent("Developer/CoreSimulator/Caches"),
            lib.appendingPathComponent("Metadata"),
        ].map { $0.standardizedFileURL.path }
    }

    /// Walks the home folder for regular files at least `minimumBytes` on disk.
    /// App bundles, photo libraries and other packages are not opened up, so
    /// nothing inside them is ever offered for deletion.
    static func largeFiles(minimumBytes: Int64, running: RunningApps) -> [CleanItem] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey,
                                      .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                      .contentModificationDateKey, .localizedTypeDescriptionKey]
        let skips = Set(largeFileSkips)
        guard let e = fm.enumerator(at: home, includingPropertiesForKeys: keys,
                                    options: [.skipsPackageDescendants],
                                    errorHandler: { _, _ in true }) else { return [] }
        var items: [CleanItem] = []
        while let url = e.nextObject() as? URL {
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            let name = url.lastPathComponent
            if v.isDirectory == true {
                // Hidden folders (.git, .docker, .orbstack…), ~/Library and project internals
                // hold data that apps and projects need, so nothing in them is offered.
                if name.hasPrefix(".") || Protection.largeFileNoGoFolders.contains(name.lowercased())
                    || skips.contains(url.standardizedFileURL.path) {
                    e.skipDescendants()
                }
                continue
            }
            guard v.isRegularFile == true, v.isSymbolicLink != true, !name.hasPrefix(".") else { continue }
            let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            guard size >= minimumBytes else { continue }
            items.append(CleanItem(url: url, category: .largeFiles, size: size,
                                   modified: v.contentModificationDate, kind: v.localizedTypeDescription,
                                   locked: Protection.lockReason(for: url, in: .largeFiles, running: running)))
        }
        return items.sorted { $0.size > $1.size }
    }
}

private extension CategoryID {
    func rootFoldersContain(_ url: URL) -> Bool {
        Scanner.rootFolders(for: self).map(\.standardizedFileURL.path).contains(url.standardizedFileURL.path)
    }
}

struct DiskInfo {
    var total: Int64 = 0
    var available: Int64 = 0
    var used: Int64 { max(total - available, 0) }

    static func current() -> DiskInfo {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) else { return DiskInfo() }
        return DiskInfo(total: Int64(v.volumeTotalCapacity ?? 0),
                        available: v.volumeAvailableCapacityForImportantUsage ?? 0)
    }
}
