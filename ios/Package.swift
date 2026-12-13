// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RedlineChecks",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "RedlineT3",
            path: "Tests/RedlineT3"
        ),
        .testTarget(name: "RedlineTests", dependencies: ["RedlineT3"], path: "Tests/RedlineTests"),
        .testTarget(name: "RepoRulesTests", path: "Tests/RepoRulesTests"),
    ]
)
