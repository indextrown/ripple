// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KkukCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "KkukCore", targets: ["KkukCore"])],
    targets: [
        .target(name: "KkukCore"),
        .testTarget(name: "KkukCoreTests", dependencies: ["KkukCore"]),
    ]
)
