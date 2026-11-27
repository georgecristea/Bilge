import AppKit
import BilgeCore

enum Tab: String, CaseIterable, Identifiable {
    case map = "Disk Map"
    case developer = "Developer"
    case big = "Big Files"
    case leftovers = "Leftovers"
    var id: String { rawValue }
}

enum Screen: Equatable {
    case main
    case review
}

/// Cancellation flag shared with the background scanners.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

@MainActor
final class AppState: ObservableObject {
    @Published var tab: Tab = .map
    @Published var screen: Screen = .main
    @Published var scanning: Tab?
    @Published var message: String?

    // Disk map with drill-down: the root map, then a stack of folders.
    @Published var diskMap: DiskMap?
    @Published var folderStack: [(url: URL, entries: [SizedEntry])] = []

    @Published var developer: [JunkCategory]?
    @Published var bigFiles: [BigFile]?
    @Published var bigFileMinMB: Int = 500
    @Published var bigFileMonths: Int = 0
    @Published var leftovers: [LeftoverApp]?

    /// Everything ticked, across tabs. Only goes anywhere through the review screen.
    @Published var selection: [String: CleanupItem] = [:]
    @Published var plan: CleanupPlan?
    @Published var lastResult: CleanupResult?

    private var cancel = CancelFlag()

    var hasFullDiskAccess: Bool { FullDiskAccess.isGranted }

    // MARK: Scanning

    func scan(_ tab: Tab) {
        cancel.set()
        let flag = CancelFlag()
        cancel = flag
        scanning = tab
        let minMB = Int64(bigFileMinMB), months = bigFileMonths
        Task.detached(priority: .userInitiated) {
            let cancelled: @Sendable () -> Bool = { flag.isSet }
            switch tab {
            case .map:
                let map = DiskMap.scan(cancelled: cancelled)
                await MainActor.run { if !flag.isSet { self.diskMap = map; self.folderStack = [] } }
            case .developer:
                let junk = DeveloperJunk.scan(cancelled: cancelled)
                await MainActor.run { if !flag.isSet { self.developer = junk } }
            case .big:
                let files = BigFiles.scan(minBytes: minMB * 1_000_000, olderThanDays: months * 30, cancelled: cancelled)
                await MainActor.run { if !flag.isSet { self.bigFiles = files } }
            case .leftovers:
                let apps = Leftovers.scan(cancelled: cancelled)
                await MainActor.run { if !flag.isSet { self.leftovers = apps } }
            }
            await MainActor.run { if !flag.isSet { self.scanning = nil } }
        }
    }

    func drill(into url: URL) {
        let flag = cancel
        scanning = .map
        Task.detached(priority: .userInitiated) {
            let entries = SizeScanner.children(of: url, cancelled: { flag.isSet })
            await MainActor.run {
                self.folderStack.append((url, entries))
                self.scanning = nil
            }
        }
    }

    func drillUp() { _ = folderStack.popLast() }

    // MARK: Selection and cleanup

    func isSelected(_ url: URL) -> Bool { selection[url.standardizedFileURL.path] != nil }

    func toggle(_ url: URL, bytes: Int64, category: String) {
        let item = CleanupItem(url: url, bytes: bytes, category: category)
        if selection.removeValue(forKey: item.id) == nil { selection[item.id] = item }
    }

    var selectedBytes: Int64 { selection.values.reduce(0) { $0 + $1.bytes } }

    func review() {
        plan = CleanupPlan(Array(selection.values))
        screen = .review
    }

    /// Called only from the review screen's confirm button, with the paths it displayed.
    func confirm(shownPaths: [String]) {
        guard let plan, let approved = plan.approve(shownPaths: shownPaths) else {
            message = "The selection changed; review it again."
            return
        }
        let result = CleanupExecutor().run(approved)
        lastResult = result
        selection = [:]
        self.plan = nil
        screen = .main
        message = "Moved \(ByteFormat.string(result.trashedBytes)) to the Trash"
            + (result.failures.isEmpty ? "." : "; \(result.failures.count) item(s) failed, see the log.")
        // Sizes changed: rescan what is on screen.
        diskMap = nil; developer = nil; bigFiles = nil; leftovers = nil; folderStack = []
    }

    func openLog() {
        let url = CleanupLog.default.url
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? "Bilge cleanup log\n".write(to: url, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(url)
    }
}

enum FullDiskAccess {
    /// Full Disk Access cannot be queried directly; reading a TCC-protected folder is the usual probe.
    static var isGranted: Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let probes = ["Library/Safari", "Library/Containers/com.apple.stocks", "Library/Mail"]
        for probe in probes {
            let url = home.appendingPathComponent(probe)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            return (try? FileManager.default.contentsOfDirectory(atPath: url.path)) != nil
        }
        return true
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
