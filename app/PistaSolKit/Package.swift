// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PistaSolKit",
    platforms: [.iOS("27.1"), .macOS("27.0")],
    products: [.library(name: "PistaSolKit", targets: ["PistaSolKit"])],
    targets: [
        .target(name: "PistaSolKit", linkerSettings: [.linkedLibrary("sqlite3")]),
        .testTarget(name: "PistaSolKitTests", dependencies: ["PistaSolKit"], resources: [.copy("Fixtures")]),
    ]
)
