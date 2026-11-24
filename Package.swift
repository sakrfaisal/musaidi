// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MusaidiCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "MusaidiCore", targets: ["MusaidiCore"])],
    targets: [
        .target(name: "MusaidiCore"),
        .testTarget(name: "MusaidiCoreTests", dependencies: ["MusaidiCore"])
    ]
)
