// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "UsApp",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "us", targets: ["UsApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")
    ],
    targets: [
        .executableTarget(
            name: "UsApp",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/UsApp"
        )
    ]
)
