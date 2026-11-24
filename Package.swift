// swift-tools-version: 5.10
// Disco is built with scripts/build.sh (plain swiftc), but this manifest lets you
// open the project in Xcode if you ever install it.
import PackageDescription

let package = Package(
    name: "Disco",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Disco", path: "Sources/Disco")
    ]
)
