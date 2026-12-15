// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Montss",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MontssCore"),
        .executableTarget(name: "Montss", dependencies: ["MontssCore"]),
        .testTarget(name: "MontssCoreTests", dependencies: ["MontssCore"]),
    ]
)
