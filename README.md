# Bilge

[![CI](https://github.com/georgecristea/Bilge/actions/workflows/ci.yml/badge.svg)](https://github.com/georgecristea/Bilge/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

**Pump the junk out of your Mac.** Bilge is a menu bar disk cleaner: it shows what fills your
disk, finds the developer junk, big old files and leftovers of deleted apps, and lets you move
what you pick to the Trash, after a review screen that lists every path and the total.

It never deletes anything permanently and stays on your Mac: no account, no network access.

> Version 0.1. Scanning is solid; the cleaning parts are deliberately conservative.

## Features

- **Disk Map.** One scan measures every top-level home folder (`~/Library`, `~/Developer`,
  `~/Downloads`, hidden ones like `~/.npm` too), other users, `/Applications`, `/Library`,
  `/opt`, `/usr/local` and `/private/var`, biggest first. What's left of the used space is shown
  as "macOS & system data" so the total matches the disk. Double-click any folder to look inside.
- **Developer junk.** Xcode DerivedData and Archives, device support files, simulators,
  Homebrew / npm / pnpm / Yarn / pip / CocoaPods / Gradle / Cargo caches, `node_modules`
  folders in your projects, and Docker, each with its size. Simulators and Docker are cleaned
  with their own tools: Bilge shows the command (`xcrun simctl delete unavailable`,
  `docker system prune`) and copies it for you; it doesn't run it.
- **Big Files.** Files over 100 MB / 500 MB / 1 GB / 5 GB in your home folder that you haven't
  opened in 3–24 months (Spotlight's "last opened" date). Sort by size or by last opened;
  double-click for Quick Look.
- **Leftovers.** Folders in `~/Library` (Application Support, Caches, Containers, Group
  Containers, Preferences, Saved Application State, …) named after apps that are no longer
  installed, grouped per app. Anything from the same vendor as an installed app is never shown.

### Safety rules

- **Trash only.** Every removal is `FileManager.trashItem`. There is no permanent delete in the code.
- **Review first.** The only path to removal is the review screen. It lists the exact paths and
  the total size; the cleanup runs only for exactly the paths that screen showed.
- **Never touched:** anything outside your home folder (`/System`, `/Library`, `/Applications`,
  `/usr`, …), your home folder's top-level folders themselves (Documents, Desktop, `~/Library`
  and its direct children such as `~/Library/Caches`), iCloud Drive
  (`~/Library/Mobile Documents`), cloud-synced folders (`~/Library/CloudStorage`), Photos
  libraries, Mail, Messages and Keychains. The rules are checked when an item is offered and
  again right before it is moved.
- **Logged.** Every cleanup (and every dry run) is appended to `~/Library/Logs/Bilge/cleanup.log`
  with each path, its size and where it went in the Trash. Open it from the menu (right-click
  the menu bar icon, or the ⋯ menu in the popover).

### Full Disk Access

Without Full Disk Access some folders can't be measured and sizes are a lower bound. Bilge
shows a banner with an **Allow…** button that opens System Settings → Privacy & Security →
Full Disk Access.

## Install

### Build from source

Requires macOS 14 or newer and Xcode 15+ (or the Xcode command line tools).

```sh
git clone https://github.com/georgecristea/Bilge.git
cd Bilge
./scripts/install.sh   # universal release build → /Applications/Bilge.app, then launches it
```

The app isn't notarized. Click the drive icon in the menu bar to open it.

## Command line

The same binary scans from the terminal. These only read; `--dry-run` goes through the same
plan → review → Trash path as the app with moving switched off, and logs a simulated cleanup.

```sh
.build/debug/Bilge --scan              # size map of the whole Mac
.build/debug/Bilge --scan ~/Library    # one folder
.build/debug/Bilge --developer
.build/debug/Bilge --big 500 6         # files over 500 MB not opened for 6 months
.build/debug/Bilge --leftovers
.build/debug/Bilge --dry-run ~/.npm/_cacache /System   # check paths against the safety rules
```

## How it works

```
Sources/BilgeCore/   no UI; tested and driven by the CLI
  SafetyPolicy       what may ever be offered for removal
  Cleanup            CleanupPlan → approve(shownPaths:) → ApprovedPlan → CleanupExecutor (Trash) + CleanupLog
  SizeScanner        allocated size on disk, parallel per folder, no symlinks, stays on one volume
  DiskMap, DeveloperJunk, BigFiles, Leftovers, BilgeCLI
Sources/Bilge/
  App/               AppDelegate + status item, AppState
  UI/                popover tabs and the review screen
```

The UI is built on [MacUtilityKit](https://github.com/georgecristea/MacUtilityKit), the toolkit
shared with the projects listed under [Related projects](#related-projects).

## Development

```sh
swift build
swift test     # safety rules, review gate, Trash executor (with a fake Trash), leftovers matching
./scripts/package-app.sh   # dist/Bilge.app and builds/latest/Bilge.app.zip
```

## Related projects

Open-source Mac utilities by the same author, built on one shared toolkit:

| Project | What it is |
|---------|------------|
| [VoxKey](https://github.com/georgecristea/VoxKey) | Push-to-talk dictation, transcribed on your Mac |
| [ClipVault](https://github.com/georgecristea/ClipVault) | Private clipboard history |
| [Upkeep](https://github.com/georgecristea/upkeep) | Keeps a curated list of Mac apps and command-line tools up to date |
| [MacUtilityKit](https://github.com/georgecristea/MacUtilityKit) | The shared SwiftUI toolkit |

## License

MIT, see [LICENSE](LICENSE).
