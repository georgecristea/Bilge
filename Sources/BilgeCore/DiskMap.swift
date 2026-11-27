import Foundation

/// The whole-Mac breakdown (issue #1): the biggest folders on the startup disk, biggest first,
/// plus what the volume itself reports, so the numbers can be compared with Finder's storage panel.
public struct DiskMap: Sendable {
    public let entries: [SizedEntry]
    public let volumeTotal: Int64
    public let volumeAvailable: Int64
    public let volumeUsed: Int64
    /// Used space not found in any scanned folder: macOS itself, snapshots, swap, purgeable space
    /// and folders Bilge could not read.
    public var unaccounted: Int64 { max(0, volumeUsed - entries.reduce(0) { $0 + $1.bytes }) }
    public var unreadable: Int { entries.reduce(0) { $0 + $1.unreadable } }

    /// The roots Bilge breaks the Mac into: every top-level home folder (so ~/Library,
    /// ~/Developer, ~/Downloads... show separately), other users, and the shared system-wide
    /// folders. The read-only system volume (`/System`) is left out; it is part of
    /// "macOS and system data".
    public static func roots(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [(URL, String)] {
        let fm = FileManager.default
        var roots: [(URL, String)] = []
        for child in (try? fm.contentsOfDirectory(at: home, includingPropertiesForKeys: nil, options: [])) ?? []
        where child.lastPathComponent != ".Trash" {
            roots.append((child, "~/" + child.lastPathComponent))
        }
        roots.append((home.appendingPathComponent(".Trash"), "Trash"))
        for other in (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: "/Users"), includingPropertiesForKeys: nil, options: [])) ?? []
        where other.standardizedFileURL.path != home.standardizedFileURL.path {
            roots.append((other, "/Users/" + other.lastPathComponent))
        }
        for path in ["/Applications", "/Library", "/opt", "/usr/local", "/private/var", "/cores"] {
            roots.append((URL(fileURLWithPath: path), path))
        }
        return roots.filter { fm.fileExists(atPath: $0.0.path) }
    }

    public static func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            cancelled: @escaping @Sendable () -> Bool = { false }) -> DiskMap {
        let roots = roots(home: home)
        let names = Dictionary(roots, uniquingKeysWith: { a, _ in a })
        let entries = SizeScanner.sizeAll(roots.map(\.0), names: names, cancelled: cancelled)
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey])
        let total = Int64(values?.volumeTotalCapacity ?? 0)
        let available = Int64(values?.volumeAvailableCapacity ?? 0)
        return DiskMap(entries: entries, volumeTotal: total, volumeAvailable: available, volumeUsed: max(0, total - available))
    }
}
