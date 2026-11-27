@testable import BilgeCore
import XCTest

final class SafetyPolicyTests: XCTestCase {
    let policy = SafetyPolicy(home: URL(fileURLWithPath: "/Users/test"))

    func testRefusesSystemAndProtectedPlaces() {
        for path in ["/System/Library", "/Library/Caches", "/Applications/Safari.app", "/usr/local/bin", "/private/var/tmp",
                     "/Users/test", "/Users/test/Documents", "/Users/test/Library", "/Users/test/Library/Caches",
                     "/Users/test/Library/Mobile Documents/com~apple~CloudDocs/a.txt",
                     "/Users/test/Library/CloudStorage/Dropbox/x",
                     "/Users/test/Pictures/Photos Library.photoslibrary",
                     "/Users/test/Pictures/Photos Library.photoslibrary/originals/a.heic",
                     "/Users/test/.Trash/old", "/Users/other/Downloads/a.dmg"] {
            XCTAssertFalse(policy.isAllowed(URL(fileURLWithPath: path)), path)
        }
    }

    func testAllowsJunkInsideHome() {
        for path in ["/Users/test/Library/Caches/Homebrew", "/Users/test/Library/Developer/Xcode/DerivedData/App-abc",
                     "/Users/test/Downloads/big.dmg", "/Users/test/.npm/_cacache", "/Users/test/code/app/node_modules"] {
            XCTAssertTrue(policy.isAllowed(URL(fileURLWithPath: path)), path)
        }
    }

    func testDotDotCannotEscape() {
        XCTAssertFalse(policy.isAllowed(URL(fileURLWithPath: "/Users/test/Downloads/../../../System")))
    }
}

final class CleanupTests: XCTestCase {
    var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("bilge-tests-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: home.appendingPathComponent("junk/a"), withIntermediateDirectories: true)
        try Data(count: 10).write(to: home.appendingPathComponent("junk/a/file"))
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }

    func testApprovalRequiresTheExactReviewedPaths() {
        let policy = SafetyPolicy(home: home)
        let plan = CleanupPlan([CleanupItem(url: home.appendingPathComponent("junk"), bytes: 10, category: "t")], policy: policy)
        XCTAssertNil(plan.approve(shownPaths: []))
        XCTAssertNil(plan.approve(shownPaths: [home.appendingPathComponent("other").path]))
        XCTAssertNotNil(plan.approve(shownPaths: [home.appendingPathComponent("junk").path]))
        XCTAssertNil(CleanupPlan([], policy: policy).approve(shownPaths: []))
    }

    func testPlanDropsRefusedAndNestedItems() {
        let policy = SafetyPolicy(home: home)
        let plan = CleanupPlan([
            CleanupItem(url: home.appendingPathComponent("junk"), bytes: 10, category: "t"),
            CleanupItem(url: home.appendingPathComponent("junk/a"), bytes: 10, category: "t"),
            CleanupItem(url: URL(fileURLWithPath: "/System"), bytes: 1, category: "t"),
        ], policy: policy)
        XCTAssertEqual(plan.items.map(\.url.lastPathComponent), ["junk"])
        XCTAssertEqual(plan.refused.count, 1)
        XCTAssertEqual(plan.totalBytes, 10)
    }

    func testExecutorUsesTrashOnlyAndLogs() throws {
        let policy = SafetyPolicy(home: home)
        let log = CleanupLog(url: home.appendingPathComponent("log.txt"))
        var trashed: [URL] = []
        let executor = CleanupExecutor(policy: policy, log: log, trash: { url in trashed.append(url); return nil })
        let junk = home.appendingPathComponent("junk")
        let plan = CleanupPlan([CleanupItem(url: junk, bytes: 10, category: "t")], policy: policy)
        let approved = try XCTUnwrap(plan.approve(shownPaths: [junk.path]))

        let dry = executor.run(approved, dryRun: true)
        XCTAssertTrue(trashed.isEmpty)
        XCTAssertEqual(dry.trashedBytes, 10)

        let real = executor.run(approved)
        XCTAssertEqual(trashed, [junk.standardizedFileURL])
        XCTAssertTrue(real.failures.isEmpty)
        let text = try String(contentsOf: log.url)
        XCTAssertTrue(text.contains("DRY RUN"))
        XCTAssertTrue(text.contains("CLEANUP"))
        XCTAssertTrue(text.contains(junk.path))
    }
}

final class LeftoverTests: XCTestCase {
    func testBundleIDFromEntryNames() {
        XCTAssertEqual(Leftovers.bundleID(fromEntryName: "com.vendor.App.plist"), "com.vendor.app")
        XCTAssertEqual(Leftovers.bundleID(fromEntryName: "com.vendor.App.savedState"), "com.vendor.app")
        XCTAssertEqual(Leftovers.bundleID(fromEntryName: "ABCDE12345.com.vendor.shared"), "com.vendor.shared")
        XCTAssertEqual(Leftovers.bundleID(fromEntryName: "group.com.vendor.app"), "com.vendor.app")
        XCTAssertNil(Leftovers.bundleID(fromEntryName: "Google"))
        XCTAssertNil(Leftovers.bundleID(fromEntryName: "Some Folder"))
    }

    func testInstalledAppsAreNeverLeftovers() {
        let installed: Set<String> = ["com.tinyspeck.slackmacgap", "com.google.chrome"]
        let vendors: Set<String> = ["com.tinyspeck", "com.google"]
        XCTAssertTrue(Leftovers.belongsToInstalled("com.tinyspeck.slackmacgap", installed: installed, installedVendors: vendors))
        XCTAssertTrue(Leftovers.belongsToInstalled("com.google.keystone.agent", installed: installed, installedVendors: vendors))
        XCTAssertFalse(Leftovers.belongsToInstalled("com.gone.app", installed: installed, installedVendors: vendors))
    }
}

final class SizeScannerTests: XCTestCase {
    func testSizesAFolder() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bilge-size-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(count: 100_000).write(to: dir.appendingPathComponent("a"))
        XCTAssertGreaterThanOrEqual(SizeScanner.size(of: dir).bytes, 100_000)
    }
}
