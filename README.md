# Mantos

A native Mac app that frees up disk space by finding caches, logs, temp files, build caches and large files, without removing anything macOS or your apps need.

## Install
1. Download **Mantos.dmg** from the [latest release](../../releases/latest).
2. Open it and drag **Mantos** into **Applications**.
3. The first time, macOS will say it can't check the app for malicious software, because Mantos isn't signed with a paid Apple Developer ID. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Mantos.

Requires macOS 14 or later.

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
