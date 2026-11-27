import Foundation

/// A group of developer leftovers (issue #2), sized item by item.
public struct JunkCategory: Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let detail: String
    public let items: [SizedEntry]
    /// For things that must be cleaned by their own tool (Docker, simulators) instead of the Trash:
    /// the command to run. Bilge shows it; it does not run it.
    public let toolCommand: String?
    public var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
}

public enum DeveloperJunk {
    public static func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            cancelled: @escaping @Sendable () -> Bool = { false }) -> [JunkCategory] {
        func path(_ relative: String) -> URL { home.appendingPathComponent(relative) }
        func children(_ relative: String) -> [SizedEntry] { SizeScanner.children(of: path(relative), cancelled: cancelled) }
        func whole(_ relatives: [String]) -> [SizedEntry] {
            SizeScanner.sizeAll(relatives.map(path).filter { FileManager.default.fileExists(atPath: $0.path) }, cancelled: cancelled)
        }

        var categories: [JunkCategory] = [
            JunkCategory(name: "Xcode DerivedData", detail: "Build products; Xcode rebuilds them when needed.",
                         items: children("Library/Developer/Xcode/DerivedData"), toolCommand: nil),
            JunkCategory(name: "Xcode Archives", detail: "Old app archives. Keep the ones you may need to symbolicate.",
                         items: children("Library/Developer/Xcode/Archives"), toolCommand: nil),
            JunkCategory(name: "Device support files", detail: "Debug symbols for iOS/watchOS versions; re-downloaded on connect.",
                         items: children("Library/Developer/Xcode/iOS DeviceSupport")
                             + children("Library/Developer/Xcode/watchOS DeviceSupport")
                             + children("Library/Developer/Xcode/tvOS DeviceSupport"), toolCommand: nil),
            JunkCategory(name: "Simulators", detail: "Simulator devices. Remove unavailable ones with simctl.",
                         items: whole(["Library/Developer/CoreSimulator/Devices", "Library/Developer/CoreSimulator/Caches"]),
                         toolCommand: "xcrun simctl delete unavailable"),
            JunkCategory(name: "Package manager caches", detail: "Downloaded packages; fetched again when needed.",
                         items: whole(["Library/Caches/Homebrew", ".npm/_cacache", "Library/Caches/pip", "Library/Caches/Yarn",
                                       "Library/Caches/pnpm", ".cache/pip", "Library/Caches/CocoaPods", ".gradle/caches",
                                       ".cargo/registry/cache"]), toolCommand: nil),
            JunkCategory(name: "node_modules", detail: "Dependency folders in your projects; `npm install` restores them.",
                         items: SizeScanner.sizeAll(findNodeModules(under: home, cancelled: cancelled), cancelled: cancelled),
                         toolCommand: nil),
            JunkCategory(name: "Docker", detail: "Images, containers and volumes live in Docker's disk image. Prune with Docker itself.",
                         items: whole(["Library/Containers/com.docker.docker"]),
                         toolCommand: "docker system prune"),
        ]
        categories = categories.filter { !$0.items.isEmpty }
        return categories.sorted { $0.bytes > $1.bytes }
    }

    /// Top-most `node_modules` folders under home, skipping `~/Library`, hidden folders and the Trash.
    public static func findNodeModules(under home: URL, maxDepth: Int = 8, cancelled: @Sendable () -> Bool = { false }) -> [URL] {
        var found: [URL] = []
        let skip: Set<String> = ["Library", ".Trash", "Pictures", "Music", "Movies"]
        guard let enumerator = FileManager.default.enumerator(
            at: home, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        while let url = enumerator.nextObject() as? URL {
            if cancelled() { break }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values?.isDirectory == true, values?.isSymbolicLink != true else { continue }
            if enumerator.level == 1, skip.contains(url.lastPathComponent) { enumerator.skipDescendants(); continue }
            if url.lastPathComponent == "node_modules" {
                found.append(url)
                enumerator.skipDescendants()
            } else if enumerator.level >= maxDepth {
                enumerator.skipDescendants()
            }
        }
        return found
    }
}
