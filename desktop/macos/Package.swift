// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AgyPager",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "AgyShared", targets: ["AgyShared"]),
        .library(name: "AgyCore", targets: ["AgyCore"]),
        .executable(name: "agypager-hooks", targets: ["AgyHooks"]),
        .executable(name: "agypager-bridge", targets: ["AgyBridge"]),
    ],
    targets: [
        .target(name: "AgyShared"),
        .target(
            name: "AgyCore",
            dependencies: ["AgyShared"]
        ),
        .executableTarget(
            name: "AgyHooks",
            dependencies: ["AgyCore", "AgyShared"]
        ),
        .executableTarget(
            name: "AgyBridge",
            dependencies: ["AgyCore", "AgyShared"]
        ),
        .testTarget(
            name: "AgySharedTests",
            dependencies: ["AgyShared"]
        ),
        .testTarget(
            name: "AgyCoreTests",
            dependencies: ["AgyCore", "AgyShared"]
        ),
    ]
)
