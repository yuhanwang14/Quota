// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Quota",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v26),
        .iOS(.v26),
        .watchOS(.v26)
    ],
    products: [
        .library(name: "QuotaDesign", targets: ["QuotaDesign"]),
        .library(
            name: "QuotaShared",
            targets: ["QuotaShared"]
        ),
        .library(
            name: "QuotaCore",
            targets: ["QuotaCore"]
        ),
        .executable(
            name: "Quota",
            targets: ["Quota"]
        )
    ],
    targets: [
        .target(
            name: "QuotaDesign",
            dependencies: ["QuotaShared"],
            resources: [
                .process("Resources")
            ]
        ),
        .target(
            name: "QuotaShared",
            path: "Sources/QuotaShared",
            resources: [
                .process("Resources")
            ]
        ),
        .target(
            name: "QuotaCore",
            dependencies: ["QuotaShared"],
            path: "Sources/QuotaCore",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "Quota",
            dependencies: ["QuotaCore", "QuotaDesign"],
            path: "Sources/Quota",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "QuotaCoreTests",
            dependencies: ["QuotaCore"],
            path: "Tests/QuotaCoreTests",
            resources: [
                .copy("SyntheticFixtures")
            ]
        ),
        .testTarget(
            name: "QuotaSharedTests",
            dependencies: ["QuotaShared"],
            path: "Tests/QuotaSharedTests"
        ),
        .testTarget(
            name: "QuotaTests",
            dependencies: ["Quota", "QuotaCore", "QuotaDesign"],
            path: "Tests/QuotaTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
