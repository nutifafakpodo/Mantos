import Foundation

/// iPhone/iPad simulators (via Apple's own `simctl`) and Android emulators.
///
/// Simulator runtimes and simulator resets go through `xcrun simctl`, the same tool
/// Xcode uses, instead of deleting files directly. Every action is re-checked against
/// the live state right before it runs.
enum DevTools {

    // MARK: Running tools

    @discardableResult
    static func run(_ tool: String, _ args: [String]) -> (status: Int32, out: Data, err: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = args
        let out = Pipe(), err = Pipe()
        task.standardOutput = out
        task.standardError = err
        do { try task.run() } catch { return (-1, Data(), error.localizedDescription) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let errText = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        task.waitUntilExit()
        return (task.terminationStatus, data, errText)
    }

    static func simctl(_ args: [String]) -> (status: Int32, out: Data, err: String) {
        run("/usr/bin/xcrun", ["simctl"] + args)
    }

    private static func json(_ args: [String]) -> [String: Any] {
        let r = simctl(args)
        guard r.status == 0 else { return [:] }
        return (try? JSONSerialization.jsonObject(with: r.out)) as? [String: Any] ?? [:]
    }

    // MARK: Simulator state

    struct Runtime {
        let identifier, runtimeID, name, platform: String
        let version: String
        let size: Int64
        let deletable: Bool
        let bundlePath: String
        let lastUsed: Date?
    }

    struct Device {
        let udid, name, runtimeID: String
        let booted: Bool
        let available: Bool
        let dataPath: String
        let dataSize: Int64
    }

    static func runtimes() -> [Runtime] {
        let iso = ISO8601DateFormatter()
        return json(["runtime", "list", "-j"]).values.compactMap { value in
            guard let r = value as? [String: Any],
                  let id = r["identifier"] as? String,
                  let rid = r["runtimeIdentifier"] as? String else { return nil }
            let version = r["version"] as? String ?? "?"
            let platform = platformName(r["platformIdentifier"] as? String ?? rid)
            return Runtime(identifier: id, runtimeID: rid, name: "\(platform) \(version)", platform: platform,
                           version: version,
                           size: (r["sizeBytes"] as? NSNumber)?.int64Value ?? 0,
                           deletable: r["deletable"] as? Bool ?? false,
                           bundlePath: r["runtimeBundlePath"] as? String ?? r["path"] as? String ?? "/",
                           lastUsed: (r["lastUsedAt"] as? String).flatMap(iso.date(from:)))
        }
    }

    static func devices() -> [Device] {
        let all = json(["list", "devices", "-j"])["devices"] as? [String: [[String: Any]]] ?? [:]
        return all.flatMap { runtimeID, list in
            list.compactMap { d in
                guard let udid = d["udid"] as? String, let name = d["name"] as? String else { return nil }
                return Device(udid: udid, name: name, runtimeID: runtimeID,
                              booted: (d["state"] as? String) == "Booted",
                              available: d["isAvailable"] as? Bool ?? true,
                              dataPath: d["dataPath"] as? String ?? "",
                              dataSize: (d["dataPathSize"] as? NSNumber)?.int64Value ?? 0)
            }
        }
    }

    private static func platformName(_ id: String) -> String {
        let s = id.lowercased()
        if s.contains("watch") { return "watchOS" }
        if s.contains("appletv") || s.contains("tvos") { return "tvOS" }
        if s.contains("xr") || s.contains("vision") { return "visionOS" }
        return "iOS"
    }

    private static func versionKey(_ v: String) -> [Int] { v.split(separator: ".").map { Int($0) ?? 0 } }

    /// The newest runtime of each platform: always kept, Xcode needs it to run apps.
    private static func newestRuntimeIDs(_ runtimes: [Runtime]) -> Set<String> {
        Set(Dictionary(grouping: runtimes, by: \.platform).values.compactMap { group in
            group.max { versionKey($0.version).lexicographicallyPrecedes(versionKey($1.version)) }?.identifier
        })
    }

    // MARK: Scanning

    static var avdFolder: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".android/avd") }

    static func scan() -> [CleanItem] {
        var items: [CleanItem] = []
        let rts = runtimes()
        let devs = devices()
        let rel = RelativeDateTimeFormatter()

        for r in rts {
            let item = CleanItem(
                url: URL(fileURLWithPath: r.bundlePath), category: .simulators, size: r.size, modified: r.lastUsed,
                kind: "Simulator runtime\(r.lastUsed.map { " · last used " + rel.localizedString(for: $0, relativeTo: Date()) } ?? "") · Xcode can download it again",
                locked: runtimeLock(r, runtimes: rts, devices: devs),
                title: "\(r.name) runtime", action: .simRuntime(id: r.identifier))
            items.append(item)
        }

        let runtimeNames = Dictionary(uniqueKeysWithValues: rts.map { ($0.runtimeID, $0.name) })
        for d in devs where d.dataSize > 50_000_000 { // fresh simulators hold ~18 MB; nothing to gain
            let deviceDir = URL(fileURLWithPath: d.dataPath).deletingLastPathComponent()
            let os = runtimeNames[d.runtimeID] ?? d.runtimeID.components(separatedBy: ".").last ?? ""
            items.append(CleanItem(
                url: deviceDir, category: .simulators, size: d.dataSize, modified: nil,
                kind: "Simulator · \(os) · Reset erases the apps and data in it",
                locked: d.booted ? "This simulator is running. Shut it down, then scan again." : nil,
                title: "Reset \(d.name) (\(os))", action: .simErase(udid: d.udid)))
        }

        let emulatorRunning = androidEmulatorRunning()
        for avd in (try? FileManager.default.contentsOfDirectory(at: avdFolder, includingPropertiesForKeys: nil)) ?? []
        where avd.pathExtension == "avd" {
            let size = Scanner.allocatedSize(of: avd)
            guard size > 0 else { continue }
            let name = avd.deletingPathExtension().lastPathComponent
            items.append(CleanItem(
                url: avd, category: .simulators, size: size, modified: nil,
                kind: "Android emulator · Removes it; create it again in Android Studio's Device Manager",
                locked: emulatorRunning ? "An Android emulator is running. Close it, then scan again." : nil,
                title: "\(name.replacingOccurrences(of: "_", with: " ")) emulator",
                action: .androidAVD(ini: avdFolder.appendingPathComponent(name + ".ini"))))
        }
        return items.sorted { $0.size > $1.size }
    }

    private static func runtimeLock(_ r: Runtime, runtimes: [Runtime], devices: [Device]) -> String? {
        if !r.deletable { return "Built into Xcode; it can't be removed separately" }
        if newestRuntimeIDs(runtimes).contains(r.identifier) {
            return "Newest \(r.platform) runtime. Xcode needs it to run your apps."
        }
        if devices.contains(where: { $0.runtimeID == r.runtimeID && $0.booted }) {
            return "A simulator using it is running. Shut it down, then scan again."
        }
        return nil
    }

    static func androidEmulatorRunning() -> Bool {
        run("/usr/bin/pgrep", ["-f", "qemu-system"]).status == 0
    }

    // MARK: Final check and removal

    /// Re-reads the live state. Nil means it's still safe to go ahead.
    static func lockReason(for item: CleanItem) -> String? {
        switch item.action {
        case .simRuntime(let id):
            let rts = runtimes()
            guard let r = rts.first(where: { $0.identifier == id }) else { return "Runtime no longer installed" }
            return runtimeLock(r, runtimes: rts, devices: devices())
        case .simErase(let udid):
            guard let d = devices().first(where: { $0.udid == udid }) else { return "Simulator no longer exists" }
            return d.booted ? "This simulator is running. Shut it down first." : nil
        case .androidAVD:
            let parent = item.url.deletingLastPathComponent().standardizedFileURL.path
            guard parent == avdFolder.standardizedFileURL.path, item.url.pathExtension == "avd" else {
                return "Not an Android emulator folder"
            }
            return androidEmulatorRunning() ? "An Android emulator is running. Close it first." : nil
        case .file:
            return "Not a simulator item"
        }
    }

    /// Carries out the action. Runtimes and resets use simctl; emulators go to the Trash.
    static func perform(_ item: CleanItem, dryRun: Bool = false) throws {
        switch item.action {
        case .simRuntime(let id):
            let r = simctl(["runtime", "delete", id] + (dryRun ? ["--dry-run"] : []))
            if r.status != 0 { throw ToolError(message: r.err.isEmpty ? "simctl could not remove the runtime" : r.err) }
        case .simErase(let udid):
            let r = simctl(["erase", udid])
            if r.status != 0 { throw ToolError(message: r.err.isEmpty ? "simctl could not reset the simulator" : r.err) }
        case .androidAVD(let ini):
            var trashed: NSURL?
            try FileManager.default.trashItem(at: item.url, resultingItemURL: &trashed)
            TrashStore.remember(trashed: trashed as URL?, original: item.url)
            if FileManager.default.fileExists(atPath: ini.path) {
                var trashedIni: NSURL?
                try? FileManager.default.trashItem(at: ini, resultingItemURL: &trashedIni)
                TrashStore.remember(trashed: trashedIni as URL?, original: ini)
            }
        case .file:
            throw ToolError(message: "Not a simulator item")
        }
    }

    struct ToolError: LocalizedError {
        let message: String
        var errorDescription: String? { message.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}
