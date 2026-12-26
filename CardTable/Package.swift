// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CardTable",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GameRules", targets: ["GameRules"]),
        .library(name: "StandIns", targets: ["StandIns"]),
        .library(name: "SharedPlay", targets: ["SharedPlay"]),
        .library(name: "NearbyPlay", targets: ["NearbyPlay"]),
    ],
    targets: [
        .target(name: "GameRules"),
        // For tests and the gallery of screens only.
        .target(name: "StandIns", dependencies: ["GameRules"]),
        .target(name: "SharedPlay", dependencies: ["GameRules"]),
        // Apple platforms only: it compiles to nothing on Linux.
        .target(name: "NearbyPlay"),
        .testTarget(name: "GameRulesTests", dependencies: ["GameRules"]),
        .testTarget(name: "StandInTests", dependencies: ["StandIns", "GameRules"]),
        .testTarget(name: "SharedPlayTests", dependencies: ["SharedPlay", "GameRules"]),
        .testTarget(name: "NearbyPlayTests", dependencies: ["NearbyPlay"]),
    ]
)
