// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DashboardCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "DashboardCore", targets: ["DashboardCore"])],
    dependencies: [
        .package(url: "https://github.com/rexcosta/gh-wrapper.git", from: "1.0.0"),
        .package(url: "https://github.com/rexcosta/feed-readers.git", from: "1.0.0"),
        .package(url: "https://github.com/rexcosta/dev-sweep.git", from: "1.0.0"),
        .package(url: "https://github.com/rexcosta/firebase-wrapper.git", from: "1.0.0"),
        .package(url: "https://github.com/rexcosta/jira-wrapper.git", from: "1.1.0"),
        .package(url: "https://github.com/rexcosta/mobile-emulators.git", revision: "d47410fd6f32ab3a854a3b6c81c57276c46cdc74"),
    ],
    targets: [
        .target(name: "DashboardCore", dependencies: [
            .product(name: "GHWrapper", package: "gh-wrapper"),
            .product(name: "RSSFeed", package: "feed-readers"),
            .product(name: "AtomFeed", package: "feed-readers"),
            .product(name: "DevSweepKit", package: "dev-sweep"),
            .product(name: "FirebaseWrapper", package: "firebase-wrapper"),
            .product(name: "JiraWrapper", package: "jira-wrapper"),
            .product(name: "AndroidWrapper", package: "mobile-emulators"),
            .product(name: "SimulatorWrapper", package: "mobile-emulators"),
        ]),
        .testTarget(name: "DashboardCoreTests", dependencies: [
            "DashboardCore",
            .product(name: "AndroidWrapper", package: "mobile-emulators"),
            .product(name: "SimulatorWrapper", package: "mobile-emulators"),
        ]),
    ]
)
