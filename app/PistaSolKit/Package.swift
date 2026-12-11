// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PistaSolKit",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "PistaSolKit", targets: ["PistaSolKit"])],
    targets: [
        // optimised in debug builds too: the shadows take fifty times as long unoptimised, and the time slider stutters
        .target(name: "PistaSolKit", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))],
                linkerSettings: [.linkedLibrary("sqlite3")]),
        .testTarget(name: "PistaSolKitTests", dependencies: ["PistaSolKit"], resources: [.copy("Fixtures")]),
    ]
)
