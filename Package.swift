// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KeymapShift",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(
            name: "KeymapShift",
            targets: ["KeymapShiftApp"]
        ),
        .executable(
            name: "KeymapShiftTestHost",
            targets: ["KeymapShiftTestHost"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")
    ],
    targets: [
        .executableTarget(
            name: "KeymapShiftApp",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/KeymapShiftApp",
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "KeymapShiftTestHost",
            path: "Sources/KeymapShiftTestHost"
        ),
        .testTarget(
            name: "KeymapShiftTests",
            dependencies: ["KeymapShiftApp"],
            path: "Tests/KeymapShiftTests"
        )
    ]
)
