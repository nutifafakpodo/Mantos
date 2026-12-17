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

    var id: String { rawValue }

    /// Clutter that's safe to think of as junk, as opposed to the user's own big files.
    static var junk: [CategoryID] { standard.filter { $0 != .largeFiles } }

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
        }
    }

    /// Whether items in this category are selected automatically after a scan.
    /// Things a person might want to keep (installers, dev caches) are not.
    var selectedByDefault: Bool {
        switch self {
        case .userCaches, .logs, .tempFiles, .xcode: true
        case .devCaches, .installers, .largeFiles, .projectJunk: false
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

    var id: URL { url }
    var name: String { url.lastPathComponent }
    var displayPath: String {
        url.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
    }
}

enum SidebarItem: Hashable {
    case overview
    case category(CategoryID)
    case folder(URL)
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
