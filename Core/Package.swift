// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TugCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "TugCore", targets: [
        "ActionsFeature", "CalendarFeature", "CleanupFeature", "ComputerFeature", "DashboardFeature", "EmulatorsFeature", "FirebaseFeature",
        "GitHubFeature", "JiraFeature", "NewsFeature", "NotesFeature", "RemindersFeature", "SessionsFeature", "Shared", "StorageFeature",
    ])],
    dependencies: [
        .package(url: "https://github.com/rexcosta/gh-wrapper.git", from: "1.0.0"),
        .package(url: "https://github.com/rexcosta/feed-readers.git", from: "1.0.0"),
        .package(url: "https://github.com/rexcosta/dev-sweep.git", from: "1.0.0"),
        .package(url: "https://github.com/rexcosta/firebase-wrapper.git", from: "1.0.0"),
        .package(url: "https://github.com/rexcosta/jira-wrapper.git", from: "1.1.0"),
        .package(url: "https://github.com/rexcosta/mobile-emulators.git", from: "1.0.1"),
        .package(url: "https://github.com/rexcosta/versioned-folder.git", from: "1.0.0"),
    ],
    targets: [
        .target(name: "Shared"),
        .target(name: "ActionsFeature", dependencies: ["Shared", .product(name: "GHWrapper", package: "gh-wrapper")]),
        .target(name: "CalendarFeature", dependencies: ["Shared"]),
        .target(name: "CleanupFeature", dependencies: ["Shared", .product(name: "DevSweepKit", package: "dev-sweep")]),
        .target(name: "ComputerFeature", dependencies: ["Shared", .product(name: "AndroidWrapper", package: "mobile-emulators")]),
        .target(name: "DashboardFeature", dependencies: ["Shared"]),
        .target(name: "EmulatorsFeature", dependencies: [
            "Shared",
            .product(name: "AndroidWrapper", package: "mobile-emulators"),
            .product(name: "SimulatorWrapper", package: "mobile-emulators"),
        ]),
        .target(name: "FirebaseFeature", dependencies: ["Shared", .product(name: "FirebaseWrapper", package: "firebase-wrapper")]),
        .target(name: "GitHubFeature", dependencies: ["Shared", .product(name: "GHWrapper", package: "gh-wrapper")]),
        .target(name: "JiraFeature", dependencies: ["Shared", .product(name: "JiraWrapper", package: "jira-wrapper")]),
        .target(name: "NewsFeature", dependencies: [
            "Shared", .product(name: "RSSFeed", package: "feed-readers"), .product(name: "AtomFeed", package: "feed-readers"),
        ]),
        .target(name: "NotesFeature", dependencies: ["Shared"]),
        .target(name: "RemindersFeature", dependencies: ["Shared"]),
        .target(name: "SessionsFeature", dependencies: ["Shared", .product(name: "GHWrapper", package: "gh-wrapper")]),
        .target(name: "StorageFeature", dependencies: ["Shared", .product(name: "VersionedFolder", package: "versioned-folder")]),
        .target(name: "TestSupport", dependencies: [
            "Shared", "StorageFeature", .product(name: "GHWrapper", package: "gh-wrapper"),
        ], path: "Tests/TestSupport"),
        .testTarget(name: "SharedTests", dependencies: ["Shared", "TestSupport"]),
        .testTarget(name: "ActionsFeatureTests", dependencies: [
            "ActionsFeature", "Shared", "StorageFeature", "TestSupport", .product(name: "GHWrapper", package: "gh-wrapper"),
        ]),
        .testTarget(name: "CalendarFeatureTests", dependencies: ["CalendarFeature", "Shared", "TestSupport"]),
        .testTarget(name: "CleanupFeatureTests", dependencies: [
            "CleanupFeature", "Shared", "TestSupport", .product(name: "DevSweepKit", package: "dev-sweep"),
        ]),
        .testTarget(name: "ComputerFeatureTests", dependencies: ["ComputerFeature", "Shared", "TestSupport"]),
        .testTarget(name: "DashboardFeatureTests", dependencies: ["DashboardFeature", "Shared", "TestSupport"]),
        .testTarget(name: "EmulatorsFeatureTests", dependencies: [
            "EmulatorsFeature", "Shared", "TestSupport",
            .product(name: "AndroidWrapper", package: "mobile-emulators"),
            .product(name: "SimulatorWrapper", package: "mobile-emulators"),
        ]),
        .testTarget(name: "FirebaseFeatureTests", dependencies: ["FirebaseFeature", "Shared", "StorageFeature", "TestSupport"]),
        .testTarget(name: "GitHubFeatureTests", dependencies: [
            "GitHubFeature", "Shared", "StorageFeature", "TestSupport", .product(name: "GHWrapper", package: "gh-wrapper"),
        ]),
        .testTarget(name: "JiraFeatureTests", dependencies: [
            "JiraFeature", "Shared", "StorageFeature", "TestSupport", .product(name: "JiraWrapper", package: "jira-wrapper"),
        ]),
        .testTarget(name: "NewsFeatureTests", dependencies: ["NewsFeature", "Shared", "StorageFeature", "TestSupport"]),
        .testTarget(name: "NotesFeatureTests", dependencies: ["NotesFeature", "Shared", "StorageFeature", "TestSupport"]),
        .testTarget(name: "RemindersFeatureTests", dependencies: ["RemindersFeature", "Shared", "StorageFeature", "TestSupport"]),
        .testTarget(name: "SessionsFeatureTests", dependencies: [
            "SessionsFeature", "Shared", "TestSupport", .product(name: "GHWrapper", package: "gh-wrapper"),
        ]),
        .testTarget(name: "StorageFeatureTests", dependencies: ["StorageFeature", "Shared", "TestSupport"]),
    ]
)
