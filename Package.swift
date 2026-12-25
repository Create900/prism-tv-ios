// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PrismTVCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "PrismTVCore",
            targets: ["PrismTVCore"]
        )
    ],
    targets: [
        .target(
            name: "PrismTVCore",
            path: "PrismTV/Core",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedLibrary("z")
            ]
        ),
        .testTarget(
            name: "PrismTVCoreTests",
            dependencies: ["PrismTVCore"],
            path: "PrismTV/Tests"
        )
    ]
)
