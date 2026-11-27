// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "Bilge",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Bilge", targets: ["Bilge"])
    ],
    dependencies: [
        .package(url: "https://github.com/georgecristea/MacUtilityKit.git", from: "0.2.0")
    ],
    targets: [
        // Scanning, safety rules, Trash and log. No UI, so it can be tested and driven from the CLI.
        .target(name: "BilgeCore"),
        .executableTarget(
            name: "Bilge",
            dependencies: [
                "BilgeCore",
                "MacUtilityKit"
            ]
        ),
        .testTarget(
            name: "BilgeCoreTests",
            dependencies: ["BilgeCore"]
        )
    ],
    swiftLanguageVersions: [.v5]
)
