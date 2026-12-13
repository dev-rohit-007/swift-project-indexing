// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftProjectIndexing",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "swift-project-indexing", targets: ["SwiftProjectIndexing"]),
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk", from: "0.9.0"),
        .package(url: "https://github.com/tuist/XcodeProj", from: "8.12.0"),
        .package(url: "https://github.com/kylef/PathKit", from: "1.0.1"),
    ],
    targets: [
        .executableTarget(
            name: "SwiftProjectIndexing",
            dependencies: [
                .product(name: "MCP", package: "swift-sdk"),
                .product(name: "XcodeProj", package: "XcodeProj"),
                .product(name: "PathKit", package: "PathKit"),
            ]
        ),
    ]
)
