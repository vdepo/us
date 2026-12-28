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
    targets: [
        .executableTarget(
            name: "UsApp",
            path: "Sources/UsApp"
        )
    ]
)
