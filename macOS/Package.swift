// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LazyLogoutMac",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "LazyLogoutCore", targets: ["LazyLogoutCore"]),
        .executable(name: "LazyLogoutMac", targets: ["LazyLogoutMac"])
    ],
    targets: [
        .target(name: "LazyLogoutCore"),
        .executableTarget(
            name: "LazyLogoutMac",
            dependencies: ["LazyLogoutCore"]
        ),
        .testTarget(
            name: "LazyLogoutCoreTests",
            dependencies: ["LazyLogoutCore"]
        )
    ],
    swiftLanguageModes: [.v5]
)
