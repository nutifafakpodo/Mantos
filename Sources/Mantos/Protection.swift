import AppKit

/// Rules that keep Mantos from removing anything that could break macOS or an app.
///
/// An item that matches a rule is *locked*: it is listed so you can see it, but it
/// can't be selected, and the cleaner checks the rules again right before removing
/// anything (an app may have been opened since the scan).
enum Protection {

    /// Cache and temp folders that belong to macOS itself without a "com.apple." prefix.
    /// macOS services keep state in these; removing them can sign you out of iCloud,
    /// reset Siri voices, break Screen Time and similar.
    static let appleOwnedNames: Set<String> = [
        "cloudkit", "familycircle", "siritts", "lsmimagecache", "arfilecache", "trickplay",
        "temporaryitems", "geoservices", "passkit", "maps", "homekit", "icloudmailagent",
        "storeassetd", "storedownloadd", "akd", "bird", "nsurlsessiond", "parsecd",
        "com.crashreporter", "metadata", "mobilesync", "photos", "sharedfilelist",
        "applemediaservices", "callhistorydb", "spotlight", "itunes", "xpc",
    ]

    /// Folders the large-files search never goes into: app data, system-managed data,
    /// and project internals where removing one file breaks the project.
    static let largeFileNoGoFolders: Set<String> = [
        "library", "applications", "node_modules", "pods", "carthage", "vendor",
        "venv", "site-packages", "build", "deriveddata", "target", "dist",
    ]

    static func isAppleOwned(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.hasPrefix("com.apple.") || n.hasPrefix("apple") || appleOwnedNames.contains(n)
    }

    /// Why an item must not be removed, or nil if removing it is safe.
    static func lockReason(for url: URL, in category: CategoryID, running: RunningApps) -> String? {
        let name = url.lastPathComponent
        switch category {
        case .userCaches, .tempFiles:
            if isAppleOwned(name) { return "Used by macOS" }
            if running.owns(name) { return "In use by an open app. Quit it, then scan again." }
        case .logs:
            if running.owns(name) { return "In use by an open app. Quit it, then scan again." }
        case .xcode:
            if url.path.contains("/CoreSimulator/") {
                if running.isRunning("com.apple.iphonesimulator") { return "Simulator is open" }
            } else if running.isRunning("com.apple.dt.xcode") {
                return "Xcode is open. Quit it, then scan again."
            }
        case .devCaches, .projectJunk:
            break // Download caches: tools fetch again what they need.
        case .installers, .largeFiles:
            if isOpen(url) { return "Open in another app (or mounted)" }
        }
        return nil
    }

    /// True if any process has the file open. Checked only for single files.
    static func isOpen(_ url: URL) -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-t", "--", url.path]
        let out = Pipe()
        task.standardOutput = out
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return false }
        task.waitUntilExit()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        return !data.isEmpty
    }
}

/// The apps open right now. Taken on the main thread, then passed to background work.
struct RunningApps: Sendable {
    let ids: Set<String>    // lowercased bundle identifiers
    let names: Set<String>  // lowercased app names

    @MainActor static func snapshot() -> RunningApps {
        let apps = NSWorkspace.shared.runningApplications
        return RunningApps(ids: Set(apps.compactMap { $0.bundleIdentifier?.lowercased() }),
                           names: Set(apps.compactMap { $0.localizedName?.lowercased() }))
    }

    func isRunning(_ bundleID: String) -> Bool { ids.contains(bundleID.lowercased()) }

    /// Whether a cache/log/temp folder name looks like it belongs to an open app,
    /// e.g. "com.spotify.client", "Spotify" or "com.google.Chrome.helper".
    func owns(_ folderName: String) -> Bool {
        let n = folderName.lowercased()
        if ids.contains(n) || names.contains(n) { return true }
        return ids.contains { n.hasPrefix($0 + ".") || $0.hasPrefix(n + ".") }
    }
}
