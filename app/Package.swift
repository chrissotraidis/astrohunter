// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AstroHunter",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AstroHunter", path: "Sources/AstroHunter"),
        .testTarget(name: "AstroHunterTests", dependencies: ["AstroHunter"])
    ]
)
