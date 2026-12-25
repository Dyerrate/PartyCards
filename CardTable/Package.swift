// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CardTable",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GameRules", targets: ["GameRules"]),
        .library(name: "LocalPlay", targets: ["LocalPlay"]),
    ],
    targets: [
        .target(name: "GameRules"),
        .target(name: "LocalPlay", dependencies: ["GameRules"]),
        .testTarget(name: "GameRulesTests", dependencies: ["GameRules"]),
        .testTarget(name: "LocalPlayTests", dependencies: ["LocalPlay", "GameRules"]),
    ]
)
