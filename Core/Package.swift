// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DashboardCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "DashboardCore", targets: ["DashboardCore"])],
    dependencies: [.package(url: "https://github.com/rexcosta/gh-wrapper.git", from: "1.0.0")],
    targets: [
        .target(name: "DashboardCore", dependencies: [.product(name: "GHWrapper", package: "gh-wrapper")]),
        .testTarget(name: "DashboardCoreTests", dependencies: ["DashboardCore"]),
    ]
)
