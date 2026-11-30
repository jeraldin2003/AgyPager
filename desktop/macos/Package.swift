// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AgyPager",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "AgyShared", targets: ["AgyShared"]),
    ],
    targets: [
        .target(name: "AgyShared"),
        .testTarget(
            name: "AgySharedTests",
            dependencies: ["AgyShared"]
        ),
    ]
)
