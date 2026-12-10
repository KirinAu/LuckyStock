// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LuckyStock",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "LuckyStock",
            path: "Sources/LuckyStock",
            swiftSettings: [.unsafeFlags(["-Osize"], .when(configuration: .release))]
        )
    ]
)
