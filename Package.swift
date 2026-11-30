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
    targets: [
        .executableTarget(
            name: "KeymapShiftApp",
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
