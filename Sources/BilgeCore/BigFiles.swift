import Foundation
import CoreServices

/// A large file and when it was last opened (issue #3).
public struct BigFile: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let bytes: Int64
    /// Spotlight's "last opened" date, falling back to the last content change.
    public let lastUsed: Date?
}

public enum BigFiles {
    /// Files of at least `minBytes` under home not opened for `olderThanDays` days, biggest first.
    /// Skips `~/Library`, the Trash, cloud folders, Photos libraries and app bundles.
    public static func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            minBytes: Int64 = 500_000_000, olderThanDays: Int = 0,
                            cancelled: @Sendable () -> Bool = { false }) -> [BigFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .totalFileAllocatedSizeKey,
                                      .contentModificationDateKey, .contentAccessDateKey]
        let policy = SafetyPolicy(home: home)
        let cutoff = Date().addingTimeInterval(-Double(olderThanDays) * 86_400)
        var found: [BigFile] = []
        guard let enumerator = FileManager.default.enumerator(
            at: home, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants]) else { return [] }
        while let url = enumerator.nextObject() as? URL {
            if cancelled() { break }
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isDirectory == true {
                if enumerator.level == 1, ["Library", ".Trash"].contains(url.lastPathComponent) { enumerator.skipDescendants() }
                if url.pathExtension == "photoslibrary" { enumerator.skipDescendants() }
                continue
            }
            guard values.isRegularFile == true, Int64(values.totalFileAllocatedSize ?? 0) >= minBytes,
                  policy.isAllowed(url) else { continue }
            let lastUsed = spotlightLastUsed(url) ?? values.contentModificationDate
            if olderThanDays > 0, let lastUsed, lastUsed > cutoff { continue }
            found.append(BigFile(url: url, bytes: Int64(values.totalFileAllocatedSize ?? 0), lastUsed: lastUsed))
        }
        return found.sorted { $0.bytes > $1.bytes }
    }

    static func spotlightLastUsed(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
