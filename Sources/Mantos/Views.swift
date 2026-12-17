import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject var state: AppState
    @AppStorage("deletePermanently") private var deletePermanently = false
    @State private var confirming = false

    var body: some View {
        NavigationSplitView {
            List(selection: $state.sidebar) {
                Label("Overview", systemImage: "sparkles").tag(SidebarItem.overview)
                Section("Clean Up") {
                    ForEach(CategoryID.junk) { cat in sidebarRow(cat) }
                }
                Section("Review") {
                    sidebarRow(.largeFiles)
                    sidebarRow(.simulators)
                    HStack {
                        Label("Trash", systemImage: "trash")
                        Spacer()
                        if !state.trashItems.isEmpty {
                            Text(formatBytes(state.trashTotal))
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .tag(SidebarItem.trash)
                }
                Section("My Folders") {
                    ForEach(state.folders, id: \.self) { folder in
                        HStack {
                            Label(folder.lastPathComponent, systemImage: "folder")
                            Spacer()
                            if state.scanningFolders.contains(folder) {
                                ProgressView().controlSize(.small)
                            } else if state.folderResults[folder] != nil {
                                Text(formatBytes(state.folderTotal(folder)))
                                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        .tag(SidebarItem.folder(folder))
                        .help(folder.path)
                        .contextMenu {
                            Button("Scan Again") { state.scanFolder(folder) }
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                            Divider()
                            Button("Remove from Mantos") { state.removeFolder(folder) }
                        }
                    }
                    Button { state.addFolder() } label: {
                        Label("Add Folder…", systemImage: "plus.circle")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color.accentColor)
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        } detail: {
            detail
        }
        .modifier(Dialogs(confirming: $confirming))
        .toolbar {
            ToolbarItem {
                Button { state.addFolder() } label: { Label("Add Folder", systemImage: "folder.badge.plus") }
                    .help("Choose a folder to scan, like your Projects folder")
            }
            ToolbarItem {
                Button { state.scanAll() } label: { Label("Scan", systemImage: "arrow.clockwise") }
                    .disabled(state.isScanning || state.cleaning)
                    .help("Scan your Mac again")
            }
        }
        .task { if !state.hasScanned { state.scanAll() } }
        .alert("Folder not added", isPresented: Binding(get: { state.folderRefusal != nil },
                                                        set: { if !$0 { state.folderRefusal = nil } })) {
            Button("OK") { state.folderRefusal = nil }
        } message: { Text(state.folderRefusal ?? "") }
    }

    private func sidebarRow(_ cat: CategoryID) -> some View {
                        HStack {
                            Label(cat.title, systemImage: cat.symbol)
                            Spacer()
                            if state.scanning.contains(cat) {
                                ProgressView().controlSize(.small)
                            } else if state.results[cat] != nil {
                                Text(formatBytes(state.totalSize(of: cat)))
                                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        .tag(SidebarItem.category(cat))
    }

    private var detail: some View {
            Group {
                switch state.sidebar ?? .overview {
                case .overview: OverviewView()
                case .category(let cat): CategoryDetailView(category: cat)
                case .folder(let url): FolderDetailView(folder: url)
                case .trash: TrashView()
                }
            }
            .safeAreaInset(edge: .bottom) { if state.sidebar != .trash { cleanBar } }
    }
}

/// The clean confirmation and the result alert.
private struct Dialogs: ViewModifier {
    @EnvironmentObject var state: AppState
    @AppStorage("deletePermanently") private var deletePermanently = false
    @Binding var confirming: Bool

    func body(content: Content) -> some View {
        content
        .confirmationDialog(confirmTitle, isPresented: $confirming) {
            Button(deletePermanently ? "Delete Permanently" : "Move to Trash", role: .destructive) {
                state.cleanSelected()
            }
        } message: {
            Text((largeCount > 0 ? "This includes \(largeCount) of your own large files. " : "")
                 + (simCount > 0 ? "\(simCount) simulator items are removed with Xcode's simulator tool and can't be undone; Xcode can download runtimes again, and reset simulators start fresh. " : "")
                 + (deletePermanently
                    ? "These items will be deleted right away and can't be recovered."
                    : "Items go to the Trash, so you can put them back. Space is freed once you empty the Trash."))
        }
        .sheet(isPresented: Binding(get: { state.cleanProgress != nil }, set: { _ in })) {
            if let progress = state.cleanProgress {
                CleanProgressSheet(progress: progress) { state.stopCleaning() }
                    .interactiveDismissDisabled()
            }
        }
        .alert(item: $state.lastReport) { report in
            Alert(title: Text("Freed \(formatBytes(report.freed))"), message: Text(reportText(report)))
        }
    }

    private var largeCount: Int { state.selectedItems.filter { $0.category == .largeFiles }.count }
    private var simCount: Int {
        // Runtimes and resets go through simctl; Android emulators go to the Trash, so they don't count.
        state.selectedItems.filter {
            if case .androidAVD = $0.action { return false }
            return $0.category == .simulators
        }.count
    }

    private var confirmTitle: String {
        "Clean \(countLabel(state.selectedItems.count, "item")) (\(formatBytes(state.selectedSize)))?"
    }

    private func reportText(_ r: CleanReport) -> String {
        var text = "\(countLabel(r.removed.count, "item")) " + (r.movedToTrash ? "moved to the Trash." : "deleted.")
        if r.movedToTrash && !r.removed.isEmpty { text += " Empty the Trash to get the space back." }
        if r.toolRemoved > 0 { text += "\n\n\(r.toolRemoved) simulator items were removed with Xcode's simulator tool." }
        if r.notStarted > 0 { text += "\n\nStopped: \(countLabel(r.notStarted, "item")) were left untouched." }
        if !r.failures.isEmpty {
            text += "\n\n\(r.failures.count) couldn't be fully removed:\n"
            text += r.failures.prefix(6).map { "• \($0.name): \($0.reason)" }.joined(separator: "\n")
            if r.failures.count > 6 { text += "\n…and \(r.failures.count - 6) more" }
        }
        return text
    }
}

extension ContentView {
    var cleanBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(countLabel(state.selectedItems.count, "item")) selected").font(.headline)
                Text(formatBytes(state.selectedSize)).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Toggle("Skip the Trash", isOn: $deletePermanently)
                .toggleStyle(.checkbox)
                .help("Delete immediately instead of moving to the Trash")
            Button {
                confirming = true
            } label: {
                if state.cleaning {
                    ProgressView().controlSize(.small).frame(width: 90)
                } else {
                    Label("Clean", systemImage: "trash").frame(width: 90)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(state.selectedItems.isEmpty || state.cleaning || state.isScanning)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
    }
}

// MARK: - Overview

struct OverviewView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                header
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], spacing: 14) {
                    ForEach(CategoryID.standard) { cat in
                        CategoryCard(category: cat)
                            .onTapGesture { state.sidebar = .category(cat) }
                    }
                }
            }
            .padding(28)
        }
        .navigationTitle("Mantos")
    }

    private var header: some View {
        HStack(spacing: 32) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 16)
                Circle()
                    .trim(from: 0, to: usedFraction)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Circle()
                    .trim(from: max(usedFraction - junkFraction, 0), to: usedFraction)
                    .stroke(Color.orange, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    Text(formatBytes(state.disk.available)).font(.title2.bold()).monospacedDigit()
                    Text("free").foregroundStyle(.secondary)
                }
            }
            .frame(width: 150, height: 150)
            .animation(.easeInOut, value: state.totalFound)

            VStack(alignment: .leading, spacing: 10) {
                if state.isScanning {
                    HStack { ProgressView().controlSize(.small); Text("Scanning your Mac…").font(.title2.bold()) }
                } else {
                    Text(formatBytes(state.totalFound)).font(.system(size: 40, weight: .bold)).monospacedDigit()
                    Text("of caches, logs and temporary files found").foregroundStyle(.secondary)
                }
                HStack(spacing: 16) {
                    legend(.accentColor, "Used \(formatBytes(state.disk.used))")
                    legend(.orange, "Cleanable \(formatBytes(state.totalFound))")
                    legend(.red, "Large files \(formatBytes(state.totalSize(of: .largeFiles)))")
                }
                .font(.callout)
                Text("Disk: \(formatBytes(state.disk.total))").font(.caption).foregroundStyle(.tertiary)
            }
            Spacer()
        }
    }

    private var usedFraction: CGFloat {
        state.disk.total > 0 ? CGFloat(state.disk.used) / CGFloat(state.disk.total) : 0
    }
    private var junkFraction: CGFloat {
        state.disk.total > 0 ? CGFloat(state.totalFound) / CGFloat(state.disk.total) : 0
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) { Circle().fill(color).frame(width: 8, height: 8); Text(text) }
    }
}

struct CategoryCard: View {
    @EnvironmentObject var state: AppState
    let category: CategoryID

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: category.symbol)
                    .font(.title2).foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(category.tint.gradient, in: RoundedRectangle(cornerRadius: 10))
                Spacer()
                if state.scanning.contains(category) { ProgressView().controlSize(.small) }
            }
            Text(category.title).font(.headline)
            Text(formatBytes(state.totalSize(of: category)))
                .font(.title3.bold()).monospacedDigit()
            Text("\(formatBytes(state.selectedSize(in: category))) selected · \(state.items(in: category).count) items")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
    }
}

// MARK: - Category detail

struct CategoryDetailView: View {
    @EnvironmentObject var state: AppState
    @AppStorage(Scanner.thresholdKey) private var thresholdMB = 500
    let category: CategoryID

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: category.symbol)
                    .font(.title).foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(category.tint.gradient, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(category.title).font(.title2.bold())
                    Text(category.subtitle).foregroundStyle(.secondary)
                    Text("\(formatBytes(state.totalSize(of: category))) safe to clean in \(state.items(in: category).count - state.lockedCount(in: category)) items")
                        .font(.callout).monospacedDigit()
                    if state.lockedCount(in: category) > 0 {
                        Label("\(state.lockedCount(in: category)) protected items are locked because removing them could affect macOS or an open app.",
                              systemImage: "lock.shield")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if category == .largeFiles {
                    Picker("Bigger than", selection: $thresholdMB) {
                        Text("100 MB").tag(100)
                        Text("250 MB").tag(250)
                        Text("500 MB").tag(500)
                        Text("1 GB").tag(1000)
                        Text("5 GB").tag(5000)
                    }
                    .fixedSize()
                    .onChange(of: thresholdMB) { state.scan(.largeFiles) }
                }
                HStack {
                    Button("Select All") { state.selectAll(in: category) }
                    Button("Select None") { state.selectNone(in: category) }
                }
                .disabled(state.items(in: category).isEmpty)
            }
            .padding(20)
            Divider()

            if state.scanning.contains(category) {
                Spacer()
                ProgressView(category == .largeFiles ? "Searching your home folder for big files…" : "Scanning…")
                Spacer()
            } else if state.items(in: category).isEmpty {
                Spacer()
                ContentUnavailableView("All clean", systemImage: "checkmark.circle",
                                       description: Text("Nothing to clean here right now."))
                Spacer()
            } else {
                List {
                    ForEach(state.items(in: category)) { item in
                        ItemRow(item: item)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .navigationTitle(category.title)
    }
}

struct ItemRow: View {
    @EnvironmentObject var state: AppState
    let item: CleanItem

    var body: some View {
        HStack(spacing: 10) {
            if let reason = item.locked {
                Image(systemName: "lock.fill").foregroundStyle(.secondary).frame(width: 16)
                    .help("Protected: \(reason)")
            } else {
                Toggle("", isOn: Binding(get: { state.selection.contains(item.url) },
                                         set: { _ in state.toggle(item) }))
                    .labelsHidden().toggleStyle(.checkbox)
            }
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(prettyName).lineLimit(1)
                Text([item.locked.map { "Protected: \($0)" }, item.kind, item.displayPath]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let date = item.modified {
                Text(date, format: .relative(presentation: .named))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(formatBytes(item.size)).monospacedDigit().frame(width: 80, alignment: .trailing)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help("Show in Finder")
        }
        .padding(.vertical, 2)
        .opacity(item.locked == nil ? 1 : 0.55)
        .contentShape(Rectangle())
        .onTapGesture { state.toggle(item) }
    }

    /// Turn bundle IDs like "com.spotify.client" into the app's real name when we can.
    private var prettyName: String {
        let name = item.name
        if name.contains("."), !name.contains(" "),
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) {
            return FileManager.default.displayName(atPath: appURL.path).replacingOccurrences(of: ".app", with: "")
                + "  (\(name))"
        }
        return name
    }
}

// MARK: - Added folder

struct FolderDetailView: View {
    @EnvironmentObject var state: AppState
    @AppStorage(Scanner.thresholdKey) private var thresholdMB = 500
    let folder: URL

    private var junk: [CleanItem] { state.folderItems(folder, .projectJunk) }
    private var large: [CleanItem] { state.folderItems(folder, .largeFiles) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path))
                    .resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(folder.lastPathComponent).font(.title2.bold())
                    Text(folder.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                        .foregroundStyle(.secondary)
                    Label("Nothing here is selected for you, and anything you clean goes to the Trash.",
                          systemImage: "lock.shield")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Picker("Large files over", selection: $thresholdMB) {
                        Text("100 MB").tag(100)
                        Text("250 MB").tag(250)
                        Text("500 MB").tag(500)
                        Text("1 GB").tag(1000)
                    }
                    .fixedSize()
                    .onChange(of: thresholdMB) { state.scanFolder(folder) }
                    HStack {
                        Button("Scan Again") { state.scanFolder(folder) }
                        Button("Remove from List") { state.removeFolder(folder) }
                            .help("Stops scanning this folder. Nothing on disk is touched.")
                    }
                }
            }
            .padding(20)
            Divider()

            if state.scanningFolders.contains(folder) {
                Spacer(); ProgressView("Scanning \(folder.lastPathComponent)…"); Spacer()
            } else if junk.isEmpty && large.isEmpty {
                Spacer()
                ContentUnavailableView("Nothing to clean", systemImage: "checkmark.circle",
                    description: Text("No rebuildable project files or large files found in this folder."))
                Spacer()
            } else {
                List {
                    if !junk.isEmpty { section(.projectJunk, junk) }
                    if !large.isEmpty { section(.largeFiles, large) }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .navigationTitle(folder.lastPathComponent)
    }

    private func section(_ cat: CategoryID, _ items: [CleanItem]) -> some View {
        Section {
            ForEach(items) { ItemRow(item: $0) }
        } header: {
            HStack {
                Label(cat.title, systemImage: cat.symbol).font(.headline)
                Text(formatBytes(items.filter { $0.locked == nil }.reduce(0) { $0 + $1.size }))
                    .foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button("Select All") {
                    state.selection.formUnion(items.filter { $0.locked == nil }.map(\.url))
                }
                Button("Select None") { state.selection.subtract(items.map(\.url)) }
            }
            .padding(.vertical, 4)
        } footer: {
            Text(cat.subtitle).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Cleaning progress

struct CleanProgressSheet: View {
    let progress: CleanProgress
    let onStop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: progress.movingToTrash ? "trash" : "trash.slash")
                    .font(.title2).foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(progress.stopping ? "Stopping…"
                         : progress.title ?? (progress.movingToTrash ? "Moving to the Trash…" : "Deleting…"))
                        .font(.headline)
                    Text("\(min(progress.done + 1, progress.total)) of \(countLabel(progress.total, "item"))")
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Text("\(Int(progress.fraction * 100))%")
                    .font(.title3.bold()).monospacedDigit()
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule()
                        .fill(LinearGradient(colors: [.teal, .accentColor], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(geo.size.width * progress.fraction, progress.fraction > 0 ? 10 : 0))
                }
            }
            .frame(height: 10)
            .animation(.easeOut(duration: 0.25), value: progress.fraction)
            .accessibilityElement()
            .accessibilityLabel("Cleaning progress")
            .accessibilityValue("\(Int(progress.fraction * 100)) percent")

            HStack {
                Text(progress.current)
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(formatBytes(progress.doneBytes)) of \(formatBytes(progress.totalBytes))")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.caption)

            HStack {
                Text(progress.stopping ? "Finishing the current item, then stopping."
                                       : "Stop ends after the current item.")
                    .font(.caption).foregroundStyle(.tertiary)
                Spacer()
                Button("Stop", action: onStop)
                    .disabled(progress.stopping)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 440)
    }
}

// MARK: - Trash

struct TrashView: View {
    @EnvironmentObject var state: AppState
    @State private var confirm: TrashAction?

    enum TrashAction: Identifiable {
        case deleteSelected, emptyAll
        var id: Int { self == .deleteSelected ? 0 : 1 }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if state.trashNeedsAccess {
                accessNeeded
            } else if state.trashLoading && state.trashItems.isEmpty {
                Spacer(); ProgressView("Reading the Trash…"); Spacer()
            } else if state.trashItems.isEmpty {
                Spacer()
                ContentUnavailableView("The Trash is empty", systemImage: "trash",
                                       description: Text("Nothing to restore or delete."))
                Spacer()
            } else {
                List {
                    ForEach(state.trashItems) { TrashRow(item: $0) }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                actionBar
            }
        }
        .navigationTitle("Trash")
        .task { state.loadTrash() }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            presenting: confirm) { action in
            Button(action == .emptyAll ? "Empty Trash" : "Delete Permanently", role: .destructive) {
                state.deleteTrash(all: action == .emptyAll)
            }
        } message: { _ in
            Text("This can't be undone.")
        }
        .alert("Trash", isPresented: Binding(get: { state.trashMessage != nil }, set: { if !$0 { state.trashMessage = nil } })) {
            Button("OK") { state.trashMessage = nil }
        } message: { Text(state.trashMessage ?? "") }
    }

    private var confirmTitle: String {
        switch confirm {
        case .emptyAll: "Delete all \(countLabel(state.trashItems.count, "item")) in the Trash (\(formatBytes(state.trashTotal)))?"
        default: "Delete \(countLabel(state.trashSelection.count, "item")) for good (\(formatBytes(state.trashSelectedSize)))?"
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "trash.fill")
                .font(.title).foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(Color.gray.gradient, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text("Trash").font(.title2.bold())
                Text("Put items back where they came from, or delete them for good. Space is only freed once they're deleted.")
                    .foregroundStyle(.secondary)
                if !state.trashItems.isEmpty {
                    Text("\(formatBytes(state.trashTotal)) in \(countLabel(state.trashItems.count, "item"))")
                        .font(.callout).monospacedDigit()
                }
            }
            Spacer()
            HStack {
                Button("Select All") { state.trashSelection = Set(state.trashItems.map(\.url)) }
                Button("Select None") { state.trashSelection.removeAll() }
                Button { state.loadTrash() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Read the Trash again")
            }
            .disabled(state.trashNeedsAccess)
        }
        .padding(20)
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(countLabel(state.trashSelection.count, "item")) selected").font(.headline)
                Text(formatBytes(state.trashSelectedSize)).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Button("Empty Trash…") { confirm = .emptyAll }
                .disabled(state.cleaning)
            Button { state.restoreSelectedTrash() } label: {
                Label("Put Back", systemImage: "arrow.uturn.backward")
            }
            .disabled(state.trashSelection.isEmpty || state.cleaning || !canRestoreSelection)
            .help(canRestoreSelection ? "Move the selected items back to where they came from"
                                      : "Some selected items have no known original location")
            Button(role: .destructive) { confirm = .deleteSelected } label: {
                Label("Delete Permanently", systemImage: "trash.slash")
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(state.trashSelection.isEmpty || state.cleaning)
        }
        .controlSize(.large)
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
    }

    private var canRestoreSelection: Bool {
        state.trashItems.filter { state.trashSelection.contains($0.url) }.allSatisfy { $0.original != nil }
    }

    private var accessNeeded: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "lock.shield").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Mantos needs Full Disk Access to show your Trash").font(.title3.bold())
            Text("macOS protects the Trash. Turn on Mantos in Privacy & Security → Full Disk Access, then quit and reopen Mantos.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 440)
            HStack {
                Button("Open Full Disk Access Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                }
                .buttonStyle(.borderedProminent)
                Button("Check Again") { state.loadTrash() }
            }
            Spacer()
        }
        .padding()
    }
}

struct TrashRow: View {
    @EnvironmentObject var state: AppState
    let item: TrashStore.Item

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { state.trashSelection.contains(item.url) },
                                     set: { _ in state.toggleTrash(item.url) }))
                .labelsHidden().toggleStyle(.checkbox)
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).lineLimit(1)
                Text(origin).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let date = item.trashedAt {
                Text(date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
            }
            Group {
                if let size = state.trashSizes[item.url] {
                    Text(formatBytes(size)).monospacedDigit()
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(width: 80, alignment: .trailing)
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless).help("Show in Finder")
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { state.toggleTrash(item.url) }
    }

    private var origin: String {
        guard let original = item.original else { return "Original location unknown" }
        let path = original.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
        return "From " + path
    }
}
