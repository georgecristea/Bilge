import Foundation

/// Headless entry point: `Bilge --scan`, `--developer`, `--big`, `--leftovers`, `--dry-run <path>...`.
/// Everything here only reads. `--dry-run` goes through the same plan → approve → executor path as
/// the app, with `dryRun: true`, so nothing is moved.
public enum BilgeCLI {
    public static let usage = """
    Usage: Bilge [command]
      (no command)          start the menu bar app
      --scan [folder]       size map of the whole Mac, or of one folder
      --developer           developer junk by category
      --big [MB] [days]     files over MB (default 500) not opened for days (default 0 = any)
      --leftovers           support files of apps that are no longer installed
      --dry-run <path>...   check paths against the safety rules and log a simulated cleanup
      --help
    """

    /// Returns nil when the arguments are not a CLI command (start the app instead).
    public static func run(_ args: [String]) -> Int32? {
        guard let command = args.first, command.hasPrefix("--") else { return nil }
        let rest = Array(args.dropFirst())
        switch command {
        case "--scan":
            if let folder = rest.first { printFolder(URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)) } else { printDiskMap() }
        case "--developer":
            for category in DeveloperJunk.scan() {
                print(row(category.bytes, category.name + (category.toolCommand.map { "  (clean with: \($0))" } ?? "")))
                for item in category.items.prefix(5) { print("    " + row(item.bytes, item.url.path)) }
                if category.items.count > 5 { print("    … \(category.items.count - 5) more") }
            }
        case "--big":
            let mb = rest.first.flatMap(Int64.init) ?? 500
            let days = rest.dropFirst().first.flatMap(Int.init) ?? 0
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            for file in BigFiles.scan(minBytes: mb * 1_000_000, olderThanDays: days) {
                print(row(file.bytes, "\(file.lastUsed.map(formatter.string) ?? "never")\t\(file.url.path)"))
            }
        case "--leftovers":
            let apps = Leftovers.scan()
            for app in apps {
                print(row(app.bytes, app.bundleID))
                for item in app.items { print("    " + row(item.bytes, item.url.path)) }
            }
            print(row(apps.reduce(0) { $0 + $1.bytes }, "total in \(apps.count) apps"))
        case "--dry-run":
            let items = rest.map { path -> CleanupItem in
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                return CleanupItem(url: url, bytes: SizeScanner.size(of: url).bytes, category: "cli")
            }
            let plan = CleanupPlan(items)
            for refused in plan.refused { print("REFUSED (\(refused.reason)): \(refused.item.url.path)") }
            print("Review: \(plan.items.count) item(s), \(ByteFormat.string(plan.totalBytes))")
            for item in plan.items { print("  " + row(item.bytes, item.url.path)) }
            guard let approved = plan.approve(shownPaths: plan.items.map(\.url.path)) else { return 0 }
            let result = CleanupExecutor().run(approved, dryRun: true)
            print("Dry run: would move \(ByteFormat.string(result.trashedBytes)) to the Trash; nothing was moved.")
            print("Logged to \(CleanupLog.default.url.path)")
        default:
            print(usage)
        }
        return 0
    }

    static func row(_ bytes: Int64, _ label: String) -> String {
        ByteFormat.string(bytes).padding(toLength: 11, withPad: " ", startingAt: 0) + label
    }

    static func printDiskMap() {
        let start = Date()
        let map = DiskMap.scan()
        print("Startup disk: \(ByteFormat.string(map.volumeUsed)) used of \(ByteFormat.string(map.volumeTotal)), \(ByteFormat.string(map.volumeAvailable)) free\n")
        for entry in map.entries.prefix(20) {
            print(row(entry.bytes, entry.name + (entry.unreadable > 0 ? "  (\(entry.unreadable) unreadable)" : "")))
        }
        let shown = map.entries.reduce(0) { $0 + $1.bytes }
        print("\n" + row(shown, "in scanned folders"))
        print(row(map.unaccounted, "macOS, system data, snapshots and unreadable folders"))
        if map.unreadable > 0 { print("\(map.unreadable) items could not be read; grant Full Disk Access for exact numbers.") }
        print(String(format: "Scanned in %.1f s", Date().timeIntervalSince(start)))
    }

    static func printFolder(_ folder: URL) {
        let entries = SizeScanner.children(of: folder)
        for entry in entries.prefix(30) { print(row(entry.bytes, entry.name + (entry.isDirectory ? "/" : ""))) }
        print(row(entries.reduce(0) { $0 + $1.bytes }, "total"))
    }
}
