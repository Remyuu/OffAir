// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OffAir",
    platforms: [.macOS(.v13)],
    products: [
        // The API: add this to your own app.
        .library(name: "OffAir", targets: ["OffAir"]),
        // The toolbox: what a tool is, and what a host that shows tools gives it.
        .library(name: "OffAirKit", targets: ["OffAirKit"]),
        // The ready-made app and command-line tool, built on both.
        .executable(name: "offair", targets: ["OffAirApp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.6"),
    ],
    targets: [
        .target(name: "OffAir"),
        .target(name: "OffAirKit", dependencies: ["OffAir"]),
        .executableTarget(name: "OffAirApp", dependencies: [
            "OffAir", "OffAirKit", .product(name: "Sparkle", package: "Sparkle"),
        ]),
        .testTarget(name: "OffAirTests", dependencies: ["OffAir"]),
        .testTarget(name: "OffAirKitTests", dependencies: ["OffAir", "OffAirKit"]),
        .testTarget(name: "OffAirAppTests", dependencies: ["OffAirApp", "OffAirKit"]),
    ]
)
