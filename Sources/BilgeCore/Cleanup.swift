import Foundation

/// One thing Bilge proposes to remove.
public struct CleanupItem: Hashable, Identifiable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let bytes: Int64
    public let category: String

    public init(url: URL, bytes: Int64, category: String) {
        self.url = url.standardizedFileURL
        self.bytes = bytes
        self.category = category
    }
}

/// What the user has picked. It cannot be executed directly: it must first be shown on the review
/// screen and turned into an `ApprovedPlan` (issue #5: no removal without review).
public struct CleanupPlan: Sendable {
    public let items: [CleanupItem]
    /// Items the safety policy refused; shown on the review screen as "will be skipped".
    public let refused: [(item: CleanupItem, reason: String)]

    public init(_ candidates: [CleanupItem], policy: SafetyPolicy = .default) {
        var allowed: [CleanupItem] = []
        var refused: [(CleanupItem, String)] = []
        var seen = Set<String>()
        for item in candidates.sorted(by: { $0.url.path < $1.url.path }) where seen.insert(item.url.path).inserted {
            // Drop items nested inside another picked item, so nothing is counted twice.
            if allowed.contains(where: { item.url.path.hasPrefix($0.url.path + "/") }) { continue }
            switch policy.check(item.url) {
            case .allowed: allowed.append(item)
            case .refused(let reason): refused.append((item, reason))
            }
        }
        items = allowed.sorted { $0.bytes > $1.bytes }
        self.refused = refused
    }

    public var totalBytes: Int64 { items.reduce(0) { $0 + $1.bytes } }

    /// The review step. `shownPaths` must be exactly the paths the review screen displayed; any
    /// mismatch (an item added or changed after review) means no approval.
    public func approve(shownPaths: [String]) -> ApprovedPlan? {
        guard !items.isEmpty, Set(shownPaths) == Set(items.map(\.url.path)), shownPaths.count == items.count else { return nil }
        return ApprovedPlan(items: items, approvedAt: Date())
    }
}

/// A plan the user has reviewed and confirmed. Only `CleanupPlan.approve` can create one.
public struct ApprovedPlan: Sendable {
    public let items: [CleanupItem]
    public let approvedAt: Date
    public var totalBytes: Int64 { items.reduce(0) { $0 + $1.bytes } }

    fileprivate init(items: [CleanupItem], approvedAt: Date) {
        self.items = items
        self.approvedAt = approvedAt
    }
}

public struct CleanupResult: Sendable {
    public struct Entry: Sendable {
        public let item: CleanupItem
        /// Where the item now lives in the Trash; nil in a dry run or on failure.
        public let trashURL: URL?
        public let error: String?
    }
    public let entries: [Entry]
    public let dryRun: Bool
    public var trashedBytes: Int64 { entries.filter { $0.error == nil }.reduce(0) { $0 + $1.item.bytes } }
    public var failures: [Entry] { entries.filter { $0.error != nil } }
}

/// Moves approved items to the Trash. There is no permanent delete anywhere in Bilge.
public struct CleanupExecutor {
    public let policy: SafetyPolicy
    public let log: CleanupLog
    private let trash: (URL) throws -> URL?

    public init(policy: SafetyPolicy = .default, log: CleanupLog = .default,
                trash: @escaping (URL) throws -> URL? = CleanupExecutor.moveToTrash) {
        self.policy = policy
        self.log = log
        self.trash = trash
    }

    public static func moveToTrash(_ url: URL) throws -> URL? {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        return resulting as URL?
    }

    /// `dryRun: true` checks everything and writes the log, but moves nothing.
    @discardableResult
    public func run(_ plan: ApprovedPlan, dryRun: Bool = false) -> CleanupResult {
        var entries: [CleanupResult.Entry] = []
        for item in plan.items {
            // Check again at the last moment: the file system may have changed since review.
            if case .refused(let reason) = policy.check(item.url) {
                entries.append(.init(item: item, trashURL: nil, error: "refused: \(reason)"))
                continue
            }
            guard FileManager.default.fileExists(atPath: item.url.path) else {
                entries.append(.init(item: item, trashURL: nil, error: "no longer exists"))
                continue
            }
            if dryRun {
                entries.append(.init(item: item, trashURL: nil, error: nil))
                continue
            }
            do {
                entries.append(.init(item: item, trashURL: try trash(item.url), error: nil))
            } catch {
                entries.append(.init(item: item, trashURL: nil, error: error.localizedDescription))
            }
        }
        let result = CleanupResult(entries: entries, dryRun: dryRun)
        log.record(result)
        return result
    }
}

/// Append-only, human-readable record of every cleanup, at `~/Library/Logs/Bilge/cleanup.log`.
public struct CleanupLog: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    public static let `default` = CleanupLog(url: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Bilge/cleanup.log"))

    public func record(_ result: CleanupResult) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        var text = "\(stamp) \(result.dryRun ? "DRY RUN" : "CLEANUP") \(result.entries.count) item(s), "
            + "\(ByteFormat.string(result.trashedBytes)) moved to Trash\(result.dryRun ? " (simulated)" : "")\n"
        for entry in result.entries {
            let status = entry.error.map { "FAILED (\($0))" } ?? (result.dryRun ? "would trash" : "trashed")
            text += "  \(status)\t\(ByteFormat.string(entry.item.bytes))\t[\(entry.item.category)]\t\(entry.item.url.path)"
            if let trashURL = entry.trashURL { text += "\t-> \(trashURL.path)" }
            text += "\n"
        }
        append(text)
    }

    func append(_ text: String) {
        guard let data = text.data(using: .utf8) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }
}

public enum ByteFormat {
    public static func string(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
