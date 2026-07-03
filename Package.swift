// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WorkoutSyncKit",
    platforms: [.iOS(.v16), .macOS(.v14)],
    products: [
        .library(name: "WorkoutSyncKit", targets: ["WorkoutSyncKit"]),
    ],
    targets: [
        .target(name: "WorkoutSyncKit"),
        .testTarget(name: "WorkoutSyncKitTests", dependencies: ["WorkoutSyncKit"]),
    ]
)
