// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ConstellateCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ConstellateCore", targets: ["ConstellateCore"])
    ],
    targets: [
        .target(name: "ConstellateCore"),
        .testTarget(name: "ConstellateCoreTests", dependencies: ["ConstellateCore"])
    ]
)
