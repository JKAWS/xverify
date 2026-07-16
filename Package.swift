// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Declutter",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Declutter",
            path: "Sources/Declutter"
        )
    ]
)
