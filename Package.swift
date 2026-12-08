// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Quota",
    platforms: [
        .macOS(.v26)
    ],
    products: [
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
            name: "QuotaCore",
            path: "Sources/QuotaCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "Quota",
            dependencies: ["QuotaCore"],
            path: "Sources/Quota"
        ),
        .testTarget(
            name: "QuotaCoreTests",
            dependencies: ["QuotaCore"],
            path: "Tests/QuotaCoreTests",
            resources: [
                .copy("SyntheticFixtures")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
