// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "cleanupcrew",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "cleanupcrew", targets: ["CleanupCrew"])
    ],
    targets: [
        .executableTarget(
            name: "CleanupCrew",
            path: "Sources/CleanupCrew"
        ),
        .testTarget(
            name: "CleanupCrewTests",
            dependencies: ["CleanupCrew"]
        )
    ]
)
