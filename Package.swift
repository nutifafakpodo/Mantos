// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Mantos",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Mantos", path: "Sources/Mantos")
    ]
)
