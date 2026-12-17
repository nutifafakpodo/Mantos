import Foundation
import SwiftUI

/// The kinds of clutter Mantos knows how to find.
enum CategoryID: String, CaseIterable, Identifiable, Hashable {
    case userCaches
    case logs
    case tempFiles
    case xcode
    case devCaches
    case installers
    case largeFiles
    case projectJunk   // only found inside folders you add
    case simulators

    var id: String { rawValue }

    /// Clutter that's safe to think of as junk, as opposed to the user's own big files.
    static var junk: [CategoryID] { standard.filter { $0 != .largeFiles && $0 != .simulators } }

    /// Categories Mantos scans on its own (folder-only kinds are left out).
    static var standard: [CategoryID] { allCases.filter { $0 != .projectJunk } }

    var title: String {
        switch self {
        case .userCaches: "App Caches"
        case .logs:       "Log Files"
        case .tempFiles:  "Temporary Files"
        case .xcode:      "Xcode Junk"
        case .devCaches:  "Developer Caches"
        case .installers: "Old Installers"
        case .largeFiles: "Large Files"
        case .projectJunk: "Rebuildable Project Files"
        case .simulators: "Simulators & Emulators"
        }
    }

    var subtitle: String {
        switch self {
        case .userCaches: "Data apps cache to load faster. Apps rebuild it when needed."
        case .logs:       "Diagnostic logs written by apps and the system for your account."
        case .tempFiles:  "Leftover temporary files older than one day."
        case .xcode:      "Derived data, simulator caches and old device support files."
        case .devCaches:  "Package-manager download caches (npm, npx, NuGet, Bun, pub, Yarn, pnpm, Gradle, Cargo…). Tools download again what they need."
        case .installers: "Disk images and installer packages sitting in Downloads."
        case .largeFiles: "The biggest files in your home folder. Review each one: these are your files, not junk."
        case .projectJunk: "Dependencies and build caches your tools recreate on demand."
        case .simulators: "Old iPhone/iPad simulator runtimes, simulator data and Android emulators. Removed with Apple's own simulator tool."
        }
    }

    var symbol: String {
        switch self {
        case .userCaches: "shippingbox"
        case .logs:       "doc.text.magnifyingglass"
        case .tempFiles:  "clock.arrow.circlepath"
        case .xcode:      "hammer"
        case .devCaches:  "terminal"
        case .installers: "externaldrive.badge.minus"
        case .largeFiles: "square.stack.3d.up.fill"
        case .projectJunk: "shippingbox.and.arrow.backward"
        case .simulators: "iphone.gen3"
        }
    }

    var tint: Color {
        switch self {
        case .userCaches: .blue
        case .logs:       .orange
        case .tempFiles:  .teal
        case .xcode:      .indigo
        case .devCaches:  .purple
        case .installers: .pink
        case .largeFiles: .red
        case .projectJunk: .green
        case .simulators: .cyan
        }
    }

    /// Whether items in this category are selected automatically after a scan.
    /// Things a person might want to keep (installers, dev caches) are not.
    var selectedByDefault: Bool {
        switch self {
        case .userCaches, .logs, .tempFiles, .xcode: true
        case .devCaches, .installers, .largeFiles, .projectJunk, .simulators: false
        }
    }
}

struct CleanItem: Identifiable, Hashable {
    let url: URL
    let category: CategoryID
    let size: Int64
    let modified: Date?
    var kind: String? = nil
    /// Set when removing this item could break macOS or an app. Locked items can't be cleaned.
    var locked: String? = nil
    /// A friendlier name than the file name, when there is one.
    var title: String? = nil
    var action: CleanAction = .file

    var id: URL { url }
    var name: String { title ?? url.lastPathComponent }
    var displayPath: String {
        url.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
    }
}

/// How an item is removed.
enum CleanAction: Hashable {
    case file                    // move to Trash, or delete
    case simRuntime(id: String)  // xcrun simctl runtime delete
    case simErase(udid: String)  // xcrun simctl erase
    case androidAVD(ini: URL)    // Trash the .avd folder and its .ini
}

enum SidebarItem: Hashable {
    case overview
    case category(CategoryID)
    case folder(URL)
    case trash
}

/// "1 item", "3 items".
func countLabel(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
