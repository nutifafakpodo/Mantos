# Mantos

A native Mac app that frees up disk space by finding caches, logs, temp files, build caches and large files, without removing anything macOS or your apps need.

## Install (free)
Mantos is free. It isn't signed with a paid Apple Developer ID, so macOS shows a warning the first time you open it. These steps get you past it once, and after that Mantos opens normally.

### 1. Download and copy the app
1. Download **Mantos.dmg** from the [latest release](../../releases/latest).
2. Open the DMG and drag **Mantos** onto the **Applications** folder.
3. Open **Mantos** from your Applications folder.

### 2. If you see "Mantos" Not Opened
macOS says *"Apple could not verify 'Mantos' is free of malware…"*. This happens with any app not signed by a paid Apple developer account; it doesn't mean anything was found in Mantos.

Click **Done**, not **Move to Trash**. Then allow Mantos using **one** of these options:

#### Option A: System Settings (no Terminal)
1. Open **System Settings → Privacy & Security**.
2. Scroll down to **Security**. You'll see a line saying *"Mantos" was blocked to protect your Mac*.
3. Click **Open Anyway**.
4. Confirm with your password or Touch ID, then click **Open Anyway** again if asked.

On recent macOS versions, right-clicking the app and choosing **Open** no longer gets past this warning. Use Option A or B.

#### Option B: Terminal (one command)
Open **Terminal** (Applications → Utilities) and run:
```bash
xattr -dr com.apple.quarantine /Applications/Mantos.app
```
This removes the "downloaded from the internet" mark macOS puts on the app. Then open Mantos as usual. Only do this for apps you trust: Mantos is open source, so you can read every line in this repo first.

### 3. First launch
- Mantos starts scanning right away. Nothing is removed until you click **Clean** and confirm.
- macOS may ask to let Mantos access **Desktop**, **Documents** or **Downloads**. Allow it if you want Mantos to look for large files and old installers there.

Requires macOS 14 (Sonoma) or later on an Apple silicon Mac (M1 or newer).

## What it finds
| Section | Where | Ticked for you |
|---|---|---|
| App Caches | `~/Library/Caches`, plus cache folders inside app data for Chromium/Electron apps (VS Code, Cursor, Postman…) | yes |
| Log Files | `~/Library/Logs` | yes |
| Temporary Files | `$TMPDIR`, untouched for 3+ days | yes |
| Xcode Junk | DerivedData, DeviceSupport, simulator caches | yes |
| Developer Caches | npm, npx, NuGet, Bun, pub, Yarn, pnpm, Gradle, Cargo, CocoaPods | no |
| Old Installers | `.dmg` / `.pkg` / `.xip` / `.iso` in Downloads | no |
| Large Files | your home folder, size limit you pick (100 MB – 5 GB) | no |
| Simulators & Emulators | old iOS/iPadOS simulator runtimes, simulator data, Android emulators | no |
| **My Folders** | any folder you add, e.g. `~/Projects` | no |

### My Folders
Add a folder (toolbar **Add Folder** or **Add Folder…** in the sidebar) and Mantos finds:
- **Rebuildable project files** your tools recreate on demand: `node_modules`, `.next`, `.nuxt`, `.svelte-kit`, `.turbo`, `.angular`, `.parcel-cache`, `.expo`, `Pods`, `.gradle`, `.cxx`, `DerivedData`, `.dart_tool`, `__pycache__` and Python tool caches. Some only count when the matching project file sits next to them: `target` (Cargo.toml), `build` (Gradle or Flutter), `.build` (Package.swift), `bin`/`obj` (.csproj/.fsproj). Each item says how it comes back, e.g. "Restore with npm install".
- **Large files** in that folder.

### Simulators & Emulators
- **Old simulator runtimes** (e.g. an older iOS version) are removed with Apple's own `xcrun simctl runtime delete`. Xcode can download them again.
- **Simulators** can be reset with `xcrun simctl erase`, which removes the apps and data installed in them.
- **Android emulators** go to the Trash. You can create them again in Android Studio's Device Manager.
- The newest runtime of each platform is always kept, and anything running is locked. Runtime removal and resets can't be undone from the Trash; the confirmation says so.

### Trash
See what's in your Trash with sizes, when each item was trashed and where it came from. Tick items to **Put Back** (to their original folder; " (restored)" is added if the name is taken) or **Delete Permanently**, or **Empty Trash**. macOS protects the Trash, so this needs **Full Disk Access**: System Settings → Privacy & Security → Full Disk Access → turn on Mantos, then reopen it.

### Progress and Stop
While cleaning, a progress window shows the percentage (by size), the item count, and the item being removed. **Stop** ends after the current item; the summary says how many items were left untouched.

## Safety rules
Mantos is built to never break macOS or your apps:
- **macOS-owned caches** (`com.apple.*`, CloudKit, Siri, Family, Maps…) are locked.
- **Open apps:** caches, logs and temp files of apps that are running are locked until you quit them, including folders whose name starts with an open app's name. Xcode data is locked while Xcode is open; running simulators and emulators are locked, and so is any runtime a running simulator uses.
- **Open files:** large files and installers that another app has open, or that are mounted, are locked.
- **Never searched:** `~/Library`, `~/Applications`, hidden folders (`.git`, `.venv`, `.docker`…), app bundles and photo libraries. Mantos also refuses to add system folders like `/System`, `/Library` or the whole disk.
- Locked items are hidden from the lists, since nothing can be done with them. Every rule is checked on each scan (a locked item appears once it's safe, e.g. after you quit the app using it) and again right before anything is removed.
- **Trash first:** items go to the Trash by default. Large files and anything from My Folders *always* go to the Trash, even with "Skip the Trash" on.
- Every clean asks you to confirm first.

## Build from source
```bash
./scripts/build_app.sh   # build/Mantos.app
./scripts/make_dmg.sh    # build/Mantos.dmg
```
Needs Xcode 16 or later (Swift 5.10+).

Builds are signed ad-hoc, so macOS treats every rebuild as a new app and forgets privacy permissions like Full Disk Access. If your login keychain has a code-signing certificate named **Mantos Local Signing**, `build_app.sh` signs with it instead and permissions stick across rebuilds.
