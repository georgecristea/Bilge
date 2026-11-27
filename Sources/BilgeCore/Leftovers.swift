import Foundation

/// Support files left behind by apps that are no longer installed (issue #4), grouped per app.
public struct LeftoverApp: Identifiable, Sendable {
    public var id: String { bundleID }
    public let bundleID: String
    public let items: [SizedEntry]
    public var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
}

public enum Leftovers {
    /// `~/Library` folders where apps keep per-app data named after their bundle identifier.
    static let libraryFolders = [
        "Application Support", "Caches", "Containers", "Group Containers", "Preferences",
        "Saved Application State", "HTTPStorages", "WebKit", "Logs", "Application Scripts", "Cookies"
    ]

    /// Bundle identifiers of every app found in the usual app folders (two levels deep), plus
    /// the apps running now.
    public static func installedBundleIDs(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Set<String> {
        var ids = Set<String>()
        let folders = ["/Applications", "/System/Applications", "/System/Library/CoreServices",
                       "/Library/Application Support", home.appendingPathComponent("Applications").path]
        for folder in folders {
            collectApps(in: URL(fileURLWithPath: folder), depth: 3, into: &ids)
        }
        return ids
    }

    private static func collectApps(in folder: URL, depth: Int, into ids: inout Set<String>) {
        guard depth > 0, let children = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return }
        for child in children {
            if child.pathExtension == "app" {
                if let id = Bundle(url: child)?.bundleIdentifier { ids.insert(id.lowercased()) }
                // Helpers and extensions inside the app own data too.
                collectApps(in: child.appendingPathComponent("Contents/Library/LoginItems"), depth: 1, into: &ids)
                collectApps(in: child.appendingPathComponent("Contents/Helpers"), depth: 1, into: &ids)
                for plugin in (try? FileManager.default.contentsOfDirectory(
                    at: child.appendingPathComponent("Contents/PlugIns"), includingPropertiesForKeys: nil)) ?? [] {
                    if let id = Bundle(url: plugin)?.bundleIdentifier { ids.insert(id.lowercased()) }
                }
            } else {
                collectApps(in: child, depth: depth - 1, into: &ids)
            }
        }
    }

    /// The bundle identifier a `~/Library` entry is named after, or nil if the name does not look
    /// like one. Strips `.plist`, `.savedState`, `.binarycookies` and a Team ID prefix
    /// (`ABCDE12345.com.vendor.app` in Group Containers).
    static func bundleID(fromEntryName name: String) -> String? {
        var id = name.lowercased()
        for suffix in [".plist", ".savedstate", ".binarycookies"] where id.hasSuffix(suffix) {
            id = String(id.dropLast(suffix.count))
        }
        var parts = id.split(separator: ".").map(String.init)
        if parts.count >= 3, parts[0].count == 10, parts[0].allSatisfy({ $0.isLetter || $0.isNumber }), parts[0] != parts[0].filter(\.isLetter) {
            parts.removeFirst() // Team ID
        }
        if parts.first == "group" { parts.removeFirst() }
        guard parts.count >= 3, ["com", "org", "net", "io", "de", "ch", "co", "app", "dev", "me", "uk", "fr", "se"].contains(parts[0]),
              parts.allSatisfy({ !$0.isEmpty && !$0.contains(" ") }) else { return nil }
        return parts.joined(separator: ".")
    }

    /// True when `id` plausibly belongs to an installed app: same identifier, one is a prefix of the
    /// other, or the same vendor (`com.vendor`). Erring towards "belongs" keeps installed apps safe.
    static func belongsToInstalled(_ id: String, installed: Set<String>, installedVendors: Set<String>) -> Bool {
        if installed.contains(id) { return true }
        let vendor = id.split(separator: ".").prefix(2).joined(separator: ".")
        if installedVendors.contains(vendor) { return true }
        return installed.contains { $0.hasPrefix(id + ".") || id.hasPrefix($0 + ".") }
    }

    public static func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            installed: Set<String>? = nil,
                            cancelled: @escaping @Sendable () -> Bool = { false }) -> [LeftoverApp] {
        let installed = installed ?? installedBundleIDs(home: home)
        let vendors = Set(installed.map { $0.split(separator: ".").prefix(2).joined(separator: ".") })
        let policy = SafetyPolicy(home: home)
        var byApp: [String: [URL]] = [:]
        for folder in libraryFolders {
            let dir = home.appendingPathComponent("Library").appendingPathComponent(folder)
            for entry in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
                guard let id = bundleID(fromEntryName: entry.lastPathComponent),
                      !id.hasPrefix("com.apple."), !id.hasPrefix("apple."), !looksLikeCommandLineTool(id),
                      !belongsToInstalled(id, installed: installed, installedVendors: vendors),
                      policy.isAllowed(entry)
                else { continue }
                byApp[id, default: []].append(entry)
            }
        }
        // Fold helpers (`com.vendor.app.login-item-helper`) into their app's group.
        for id in byApp.keys.sorted(by: { $0.count > $1.count }) {
            if let parent = byApp.keys.filter({ id.hasPrefix($0 + ".") }).min(by: { $0.count < $1.count }) {
                byApp[parent, default: []] += byApp.removeValue(forKey: id) ?? []
            }
        }
        let apps = byApp.map { id, urls in LeftoverApp(bundleID: id, items: SizeScanner.sizeAll(urls, cancelled: cancelled)) }
        return apps.filter { !$0.items.isEmpty }.sorted { $0.bytes > $1.bytes }
    }

    /// Command-line tools have no app bundle to look for, so their data would always look orphaned.
    static func looksLikeCommandLineTool(_ id: String) -> Bool {
        id.hasPrefix("org.swift.") || id.hasSuffix(".cli") || id.contains(".cli.")
    }
}
