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
| App Caches | `~/Library/Caches` | yes |
| Log Files | `~/Library/Logs` | yes |
| Temporary Files | `$TMPDIR`, untouched for 3+ days | yes |
| Xcode Junk | DerivedData, DeviceSupport, simulator caches | yes |
| Developer Caches | npm, npx, NuGet, Bun, pub, Yarn, pnpm, Gradle, Cargo, CocoaPods | no |
| Old Installers | `.dmg` / `.pkg` / `.xip` / `.iso` in Downloads | no |
| Large Files | your home folder, size limit you pick (100 MB – 5 GB) | no |
| **My Folders** | any folder you add, e.g. `~/Projects` | no |

### My Folders
Add a folder (toolbar **Add Folder** or **Add Folder…** in the sidebar) and Mantos finds:
- **Rebuildable project files** your tools recreate on demand: `node_modules`, `.next`, `.nuxt`, `.svelte-kit`, `.turbo`, `.angular`, `.parcel-cache`, `.expo`, `Pods`, `.gradle`, `.cxx`, `DerivedData`, `.dart_tool`, `__pycache__` and Python tool caches. Some only count when the matching project file sits next to them: `target` (Cargo.toml), `build` (Gradle or Flutter), `.build` (Package.swift), `bin`/`obj` (.csproj/.fsproj). Each item says how it comes back, e.g. "Restore with npm install".
- **Large files** in that folder.

## Safety rules
Mantos is built to never break macOS or your apps:
- **macOS-owned caches** (`com.apple.*`, CloudKit, Siri, Family, Maps…) are locked.
- **Open apps:** caches, logs and temp files of apps that are running are locked until you quit them. Xcode and Simulator data is locked while they're open.
- **Open files:** large files and installers that another app has open, or that are mounted, are locked.
- **Never searched:** `~/Library`, `~/Applications`, hidden folders (`.git`, `.venv`, `.docker`…), app bundles and photo libraries. Mantos also refuses to add system folders like `/System`, `/Library` or the whole disk.
- Locked items show a 🔒 and the reason. They can't be selected, and every rule is checked again right before anything is removed.
- **Trash first:** items go to the Trash by default. Large files and anything from My Folders *always* go to the Trash, even with "Skip the Trash" on.
- Every clean asks you to confirm first.

## Build from source
```bash
./scripts/build_app.sh   # build/Mantos.app
./scripts/make_dmg.sh    # build/Mantos.dmg
```
Needs Xcode 16 or later (Swift 5.10+).
