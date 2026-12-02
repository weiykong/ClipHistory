// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ClipHistory",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "ClipHistoryCore",
            path: "Sources/ClipHistoryCore"
        ),
        .executableTarget(
            name: "ClipHistory",
            dependencies: ["ClipHistoryCore"],
            path: "Sources/ClipHistory"
        ),
        .testTarget(
            name: "ClipHistoryTests",
            dependencies: ["ClipHistoryCore"],
            path: "Tests/ClipHistoryTests"
        ),
    ]
)
