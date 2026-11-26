// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AprilDesktop",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "AprilDesktop",
            path: "Sources/AprilDesktop"
        )
    ]
)
