// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OffAir",
    platforms: [.macOS(.v13)],
    products: [
        // The API: add this to your own app.
        .library(name: "OffAir", targets: ["OffAir"]),
        // The ready-made app and command-line tool, built on the library.
        .executable(name: "offair", targets: ["OffAirApp"]),
    ],
    targets: [
        .target(name: "OffAir"),
        .executableTarget(name: "OffAirApp", dependencies: ["OffAir"]),
        .testTarget(name: "OffAirTests", dependencies: ["OffAir"]),
        .testTarget(name: "OffAirAppTests", dependencies: ["OffAirApp"]),
    ]
)
