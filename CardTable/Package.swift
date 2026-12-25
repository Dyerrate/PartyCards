// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CardTable",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GameRules", targets: ["GameRules"]),
        .library(name: "LocalPlay", targets: ["LocalPlay"]),
        .library(name: "SharedPlay", targets: ["SharedPlay"]),
    ],
    targets: [
        .target(name: "GameRules"),
        .target(name: "LocalPlay", dependencies: ["GameRules"]),
        .target(name: "SharedPlay", dependencies: ["GameRules", "LocalPlay"]),
        .testTarget(name: "GameRulesTests", dependencies: ["GameRules"]),
        .testTarget(name: "LocalPlayTests", dependencies: ["LocalPlay", "GameRules"]),
        .testTarget(name: "SharedPlayTests", dependencies: ["SharedPlay", "GameRules"]),
    ]
)
