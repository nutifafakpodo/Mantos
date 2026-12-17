import Foundation
import SwiftUI
import AppKit

@MainActor
final class AppState: ObservableObject {
    @Published var results: [CategoryID: [CleanItem]] = [:]
    @Published var selection: Set<URL> = []
    @Published var scanning: Set<CategoryID> = []
    @Published var cleaning = false
    @Published var hasScanned = false
    @Published var disk = DiskInfo.current()
    @Published var lastReport: CleanReport?
    @Published var cleanProgress: CleanProgress?

    // Trash
    @Published var trashItems: [TrashStore.Item] = []
    @Published var trashSizes: [URL: Int64] = [:]
    @Published var trashSelection: Set<URL> = []
    @Published var trashNeedsAccess = false
    @Published var trashLoading = false
    @Published var trashMessage: String?
    private var stopFlag = StopFlag()
    @Published var sidebar: SidebarItem? = .overview

    // Folders you add (e.g. Projects). Saved between launches.
    @Published var folders: [URL] = FolderScanner.addedFolders
    @Published var folderResults: [URL: [CleanItem]] = [:]
    @Published var scanningFolders: Set<URL> = []
    @Published var folderRefusal: String?

    var isScanning: Bool { !scanning.isEmpty || !scanningFolders.isEmpty }

    func items(in category: CategoryID) -> [CleanItem] { results[category] ?? [] }

    /// Bytes that can safely be cleaned (locked items don't count).
    func totalSize(of category: CategoryID) -> Int64 {
        items(in: category).filter { $0.locked == nil }.reduce(0) { $0 + $1.size }
    }

    /// What the lists show: locked items are hidden, since nothing can be done with them.
    /// They're still checked on every scan and appear once they become safe.
    func visibleItems(in category: CategoryID) -> [CleanItem] { items(in: category).filter { $0.locked == nil } }

    var totalFound: Int64 { CategoryID.junk.reduce(0) { $0 + totalSize(of: $1) } }

    /// Everything selected, once each (a large file can show up both in Large Files and in a folder).
    var selectedItems: [CleanItem] {
        var seen = Set<URL>()
        return (results.values.flatMap { $0 } + folderResults.values.flatMap { $0 })
            .filter { selection.contains($0.url) && seen.insert($0.url).inserted }
    }

    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + $1.size } }

    func selectedSize(in category: CategoryID) -> Int64 {
        items(in: category).filter { selection.contains($0.url) }.reduce(0) { $0 + $1.size }
    }

    // MARK: Scanning

    func scanAll() {
        for category in CategoryID.standard { scan(category) }
        for folder in folders { scanFolder(folder) }
        loadTrash()
    }

    // MARK: Folders

    func folderItems(_ folder: URL, _ category: CategoryID) -> [CleanItem] {
        (folderResults[folder] ?? []).filter { $0.category == category && $0.locked == nil }
    }

    func folderTotal(_ folder: URL) -> Int64 {
        (folderResults[folder] ?? []).filter { $0.locked == nil }.reduce(0) { $0 + $1.size }
    }

    func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add Folder"
        panel.message = "Choose folders for Mantos to scan, like your Projects folder."
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let url = url.standardizedFileURL
            if let reason = FolderScanner.refusalReason(for: url) {
                folderRefusal = "Can't add \(url.lastPathComponent): \(reason)"
                continue
            }
            guard !folders.contains(url) else { continue }
            folders.append(url)
            scanFolder(url)
        }
        saveFolders()
        if let last = panel.urls.last?.standardizedFileURL, folders.contains(last) { sidebar = .folder(last) }
    }

    /// Removes the folder from Mantos's list. Nothing on disk is touched.
    func removeFolder(_ folder: URL) {
        selection.subtract((folderResults[folder] ?? []).map(\.url))
        folders.removeAll { $0 == folder }
        folderResults[folder] = nil
        if sidebar == .folder(folder) { sidebar = .overview }
        saveFolders()
    }

    private func saveFolders() {
        UserDefaults.standard.set(folders.map(\.path), forKey: FolderScanner.foldersKey)
    }

    func scanFolder(_ folder: URL) {
        guard !scanningFolders.contains(folder) else { return }
        scanningFolders.insert(folder)
        let running = RunningApps.snapshot()
        let threshold = Scanner.largeFileThreshold
        Task {
            let items = await Task.detached(priority: .userInitiated) {
                FolderScanner.scan(folder, minimumLargeFile: threshold, running: running)
            }.value
            self.selection.subtract((self.folderResults[folder] ?? []).map(\.url))
            self.folderResults[folder] = items
            self.scanningFolders.remove(folder)
        }
    }

    func scan(_ category: CategoryID) {
        guard !scanning.contains(category) else { return }
        scanning.insert(category)
        let running = RunningApps.snapshot()
        Task {
            let items = await Task.detached(priority: .userInitiated) {
                await Scanner.scan(category, running: running)
            }.value
            // Drop stale selection for this category, then apply defaults.
            let old = Set(self.items(in: category).map(\.url))
            self.selection.subtract(old)
            if category.selectedByDefault { self.selection.formUnion(items.filter { $0.locked == nil }.map(\.url)) }
            self.results[category] = items
            self.scanning.remove(category)
            if self.scanning.isEmpty { self.hasScanned = true }
            self.disk = DiskInfo.current()
        }
    }

    // MARK: Selection

    func toggle(_ item: CleanItem) {
        guard item.locked == nil else { return }
        if selection.contains(item.url) { selection.remove(item.url) } else { selection.insert(item.url) }
    }

    func selectAll(in category: CategoryID) {
        selection.formUnion(items(in: category).filter { $0.locked == nil }.map(\.url))
    }
    func selectNone(in category: CategoryID) { selection.subtract(items(in: category).map(\.url)) }

    // MARK: Cleaning

    func cleanSelected() {
        let targets = selectedItems.filter { $0.locked == nil }
        guard !targets.isEmpty, !cleaning else { return }
        cleaning = true
        let permanent = UserDefaults.standard.bool(forKey: "deletePermanently")
        let running = RunningApps.snapshot()
        let stop = StopFlag()
        stopFlag = stop
        let totalBytes = targets.reduce(0) { $0 + $1.size }
        cleanProgress = CleanProgress(total: targets.count, done: 0, totalBytes: totalBytes, doneBytes: 0,
                                      current: targets[0].name, movingToTrash: !permanent)
        Task {
            let report = await Task.detached(priority: .userInitiated) {
                Cleaner.remove(targets, permanently: permanent, running: running, stop: stop) { done, bytes, current in
                    DispatchQueue.main.async {
                        self.cleanProgress?.done = done
                        self.cleanProgress?.doneBytes = bytes
                        self.cleanProgress?.current = current
                    }
                }
            }.value
            let removed = Set(report.removed)
            for category in CategoryID.allCases {
                results[category]?.removeAll { removed.contains($0.url) }
            }
            for folder in folderResults.keys {
                folderResults[folder]?.removeAll { removed.contains($0.url) }
            }
            selection.subtract(removed)
            disk = DiskInfo.current()
            loadTrash()
            cleanProgress?.done = targets.count
            cleanProgress?.doneBytes = totalBytes
            try? await Task.sleep(nanoseconds: 400_000_000) // let the bar reach the end
            cleanProgress = nil
            cleaning = false
            try? await Task.sleep(nanoseconds: 350_000_000) // let the sheet close before the summary
            lastReport = report
        }
    }

    // MARK: Trash

    var trashTotal: Int64 { trashItems.reduce(0) { $0 + (trashSizes[$1.url] ?? 0) } }
    var trashSelectedSize: Int64 { trashSelection.reduce(0) { $0 + (trashSizes[$1] ?? 0) } }

    func loadTrash() {
        guard !trashLoading else { return }
        trashLoading = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { TrashStore.list() }.value
            switch result {
            case .needsAccess:
                trashNeedsAccess = true
                trashItems = []
            case .items(let items):
                trashNeedsAccess = false
                trashItems = items
                trashSelection.formIntersection(items.map(\.url))
                for item in items where trashSizes[item.url] == nil {
                    Task.detached(priority: .utility) {
                        let size = Scanner.allocatedSize(of: item.url)
                        await MainActor.run { self.trashSizes[item.url] = size }
                    }
                }
            }
            trashLoading = false
        }
    }

    func toggleTrash(_ url: URL) {
        if trashSelection.contains(url) { trashSelection.remove(url) } else { trashSelection.insert(url) }
    }

    func restoreSelectedTrash() {
        let items = trashItems.filter { trashSelection.contains($0.url) }
        var restored = 0
        var problems: [String] = []
        for item in items {
            do { _ = try TrashStore.restore(item); restored += 1 }
            catch { problems.append("• \(item.name): \(error.localizedDescription)") }
        }
        trashSelection.removeAll()
        trashMessage = "\(countLabel(restored, "item")) put back where they came from."
            + (problems.isEmpty ? "" : "\n\nNot restored:\n" + problems.joined(separator: "\n"))
        loadTrash()
    }

    /// Permanently deletes the selected Trash items (or all of them), with the progress window.
    func deleteTrash(all: Bool) {
        let targets = trashItems.filter { all || trashSelection.contains($0.url) }
        guard !targets.isEmpty, !cleaning else { return }
        cleaning = true
        let stop = StopFlag()
        stopFlag = stop
        let sizes = trashSizes
        let total = targets.reduce(0) { $0 + (sizes[$1.url] ?? 0) }
        cleanProgress = CleanProgress(title: "Deleting from the Trash…", total: targets.count, done: 0,
                                      totalBytes: max(total, 1), doneBytes: 0,
                                      current: targets[0].name, movingToTrash: false)
        Task {
            let (deleted, problems, notStarted) = await Task.detached(priority: .userInitiated) {
                var deleted = 0, done: Int64 = 0, problems: [String] = [], notStarted = 0
                for (i, item) in targets.enumerated() {
                    if stop.isSet { notStarted = targets.count - i; break }
                    DispatchQueue.main.async { self.cleanProgress?.done = i; self.cleanProgress?.current = item.name }
                    do { try TrashStore.deletePermanently(item.url); deleted += 1 }
                    catch { problems.append("• \(item.name): \(error.localizedDescription)") }
                    done += sizes[item.url] ?? 0
                    let soFar = done
                    DispatchQueue.main.async { self.cleanProgress?.done = i + 1; self.cleanProgress?.doneBytes = soFar }
                }
                return (deleted, problems, notStarted)
            }.value
            try? await Task.sleep(nanoseconds: 400_000_000)
            cleanProgress = nil
            cleaning = false
            trashSelection.removeAll()
            disk = DiskInfo.current()
            loadTrash()
            try? await Task.sleep(nanoseconds: 350_000_000)
            trashMessage = "\(countLabel(deleted, "item")) deleted for good."
                + (notStarted > 0 ? " Stopped: \(countLabel(notStarted, "item")) left in the Trash." : "")
                + (problems.isEmpty ? "" : "\n\nCouldn't delete:\n" + problems.joined(separator: "\n"))
        }
    }

    /// Stops after the item being removed right now. Nothing is left half-done.
    func stopCleaning() {
        stopFlag.set()
        cleanProgress?.stopping = true
    }
}

struct CleanProgress {
    var title: String? = nil   // overrides the default heading
    var total: Int
    var done: Int
    var totalBytes: Int64
    var doneBytes: Int64
    var current: String
    var movingToTrash: Bool
    var stopping = false

    var fraction: Double { totalBytes > 0 ? min(Double(doneBytes) / Double(totalBytes), 1) : 0 }
}

/// A thread-safe "please stop" switch shared with the background cleaner.
final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}

struct CleanReport: Identifiable {
    let id = UUID()
    var removed: [URL] = []
    var freed: Int64 = 0
    var failures: [(name: String, reason: String)] = []
    var movedToTrash: Bool
    var notStarted = 0   // items left alone because you pressed Stop
    var toolRemoved = 0  // simulator items removed with simctl (they can't go to the Trash)
}

enum Cleaner {
    static func remove(_ items: [CleanItem], permanently: Bool, running: RunningApps,
                       stop: StopFlag, progress: @escaping (Int, Int64, String) -> Void) -> CleanReport {
        var report = CleanReport(movedToTrash: !permanently)
        let fm = FileManager.default
        var bytesDone: Int64 = 0
        for (index, item) in items.enumerated() {
            if stop.isSet {
                report.notStarted = items.count - index
                break
            }
            progress(index, bytesDone, item.name)
            defer { bytesDone += item.size; progress(index + 1, bytesDone, item.name) }
            guard Scanner.isSafeToRemove(item) else {
                report.failures.append((item.name, "Outside the folders Mantos is allowed to clean."))
                continue
            }
            // Check again: an app may have been opened, or a file opened, since the scan.
            if let reason = Protection.lockReason(for: item.url, in: item.category, running: running) {
                report.failures.append((item.name, "Skipped: \(reason)"))
                continue
            }
            // Simulators and emulators: re-check live state, then use simctl / the Trash.
            if item.category == .simulators {
                if let reason = DevTools.lockReason(for: item) {
                    report.failures.append((item.name, "Skipped: \(reason)"))
                    continue
                }
                do {
                    try DevTools.perform(item)
                    report.removed.append(item.url)
                    report.freed += item.size
                    report.toolRemoved += 1
                } catch {
                    report.failures.append((item.name, error.localizedDescription))
                }
                continue
            }
            // Your own large files always go to the Trash, so a mistake can be undone.
            // Same for anything found in a folder you added.
            let permanently = permanently && item.category != .largeFiles && item.category != .projectJunk
            do {
                if permanently {
                    try fm.removeItem(at: item.url)
                } else {
                    var trashed: NSURL?
                    try fm.trashItem(at: item.url, resultingItemURL: &trashed)
                    TrashStore.remember(trashed: trashed as URL?, original: item.url)
                }
                report.removed.append(item.url)
                report.freed += item.size
            } catch {
                // A folder may be partly removable (some files in use or protected).
                if permanently, item.category != .largeFiles, removeContents(of: item.url) {
                    report.freed += max(item.size - Scanner.allocatedSize(of: item.url), 0)
                    report.failures.append((item.name, "Partly cleaned; some files are in use or protected."))
                } else {
                    report.failures.append((item.name, error.localizedDescription))
                }
            }
        }
        return report
    }

    /// Best-effort: delete what can be deleted inside a folder. Returns true if anything went.
    private static func removeContents(of folder: URL) -> Bool {
        let fm = FileManager.default
        guard let kids = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return false }
        var any = false
        for kid in kids where (try? fm.removeItem(at: kid)) != nil { any = true }
        return any
    }
}
