import Foundation

/// A folder or file with its size on disk.
public struct SizedEntry: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let name: String
    public let bytes: Int64
    public let isDirectory: Bool
    /// Items that could not be read (usually missing Full Disk Access); the size is then a lower bound.
    public let unreadable: Int

    public init(url: URL, name: String? = nil, bytes: Int64, isDirectory: Bool, unreadable: Int = 0) {
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.bytes = bytes
        self.isDirectory = isDirectory
        self.unreadable = unreadable
    }
}

/// Measures allocated size on disk (what Finder calls "on disk"), without following symlinks or
/// leaving the volume. Hard-linked files are counted once per measured folder.
public enum SizeScanner {
    static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
        .linkCountKey, .fileResourceIdentifierKey, .volumeIdentifierKey
    ]

    /// Total size of `url` and everything below it.
    public static func size(of url: URL, cancelled: @Sendable () -> Bool = { false }) -> (bytes: Int64, unreadable: Int) {
        let values = try? url.resourceValues(forKeys: Set(keys))
        if values?.isSymbolicLink == true { return (0, 0) }
        guard values?.isDirectory == true else {
            return (Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0), values == nil ? 1 : 0)
        }
        let volume = values?.volumeIdentifier as? NSObject
        var total: Int64 = 0
        var unreadable = 0
        var seenLinks = Set<NSObject>()
        let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: keys, options: [],
            errorHandler: { _, _ in unreadable += 1; return true })
        while let child = enumerator?.nextObject() as? URL {
            if cancelled() { break }
            guard let v = try? child.resourceValues(forKeys: Set(keys)) else { unreadable += 1; continue }
            if v.isDirectory == true {
                // Stay on this volume (skips mounted disk images and network shares).
                if let volume, let childVolume = v.volumeIdentifier as? NSObject, !childVolume.isEqual(volume) {
                    enumerator?.skipDescendants()
                }
                continue
            }
            if (v.linkCount ?? 1) > 1, let fileID = v.fileResourceIdentifier as? NSObject {
                if !seenLinks.insert(fileID).inserted { continue }
            }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return (total, unreadable)
    }

    /// Sizes each direct child of `folder` in parallel, biggest first.
    public static func children(of folder: URL, cancelled: @escaping @Sendable () -> Bool = { false }) -> [SizedEntry] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [])) ?? []
        return sizeAll(urls, cancelled: cancelled)
    }

    /// Sizes the given URLs in parallel, biggest first. Missing paths are dropped.
    public static func sizeAll(_ urls: [URL], names: [URL: String] = [:], cancelled: @escaping @Sendable () -> Bool = { false }) -> [SizedEntry] {
        let results = UnsafeMutableBufferPointer<SizedEntry?>.allocate(capacity: urls.count)
        results.initialize(repeating: nil)
        defer { results.deallocate() }
        DispatchQueue.concurrentPerform(iterations: urls.count) { index in
            let url = urls[index]
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isSymbolicLink != true else { return }
            let measured = size(of: url, cancelled: cancelled)
            results[index] = SizedEntry(url: url, name: names[url], bytes: measured.bytes,
                                        isDirectory: values.isDirectory == true, unreadable: measured.unreadable)
        }
        return results.compactMap { $0 }.sorted { $0.bytes > $1.bytes }
    }
}
