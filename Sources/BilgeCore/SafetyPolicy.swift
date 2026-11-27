import Foundation

/// The rules that decide whether Bilge may ever offer a path for removal (issue #5).
///
/// Bilge only removes things inside the user's home folder, and never:
/// - the home folder itself, `~/Library`, or any top-level home folder (Documents, Desktop, ...);
/// - iCloud Drive (`~/Library/Mobile Documents`) or other cloud-synced folders (`~/Library/CloudStorage`);
/// - a Photos library (`*.photoslibrary`) or anything inside one;
/// - anything under `/System`, `/Library`, `/Applications`, `/usr`, `/bin`, `/sbin`, `/private`, `/opt`.
///
/// Scanning may look anywhere; removal is checked here, both when an item is offered and again
/// right before it is moved to the Trash.
public struct SafetyPolicy: Sendable {
    public let home: URL

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home.standardizedFileURL.resolvingSymlinksInPath()
    }

    public static let `default` = SafetyPolicy()

    /// Folders directly under home that are never offered themselves (their contents may be).
    static let protectedHomeChildren: Set<String> = [
        "Library", "Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music",
        "Applications", "Public", "Developer", ".Trash"
    ]

    /// Paths under home that are never touched, nor anything inside them.
    static let protectedHomeSubtrees: [String] = [
        "Library/Mobile Documents",   // iCloud Drive
        "Library/CloudStorage",       // Dropbox, OneDrive, Google Drive, ...
        "Library/Keychains",
        "Library/Mail",
        "Library/Messages",
        "Library/Photos",
        "Library/Containers/com.apple.CloudDocs.MobileDocumentsFileProvider",
        ".Trash"
    ]

    public enum Verdict: Equatable, Sendable {
        case allowed
        case refused(String)

        public var isAllowed: Bool { self == .allowed }
    }

    public func check(_ url: URL) -> Verdict {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        let path = resolved.path
        let homePath = home.path

        if path.split(separator: "/").contains(where: { $0.hasSuffix(".photoslibrary") }) {
            return .refused("Photos library")
        }
        guard path.hasPrefix(homePath + "/") else {
            return .refused("outside the home folder")
        }
        let relative = String(path.dropFirst(homePath.count + 1))
        if relative.isEmpty || Self.protectedHomeChildren.contains(relative) {
            return .refused("top-level home folder")
        }
        for subtree in Self.protectedHomeSubtrees where relative == subtree || relative.hasPrefix(subtree + "/") {
            return .refused("protected folder (\(subtree))")
        }
        // ~/Library/<X> itself (Caches, Application Support, Preferences, ...) is a system-managed parent.
        let parts = relative.split(separator: "/")
        if parts.count == 2, parts[0] == "Library" {
            return .refused("system part of ~/Library")
        }
        return .allowed
    }

    public func isAllowed(_ url: URL) -> Bool { check(url).isAllowed }
}
