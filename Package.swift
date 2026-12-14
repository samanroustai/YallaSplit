// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YallaSplit",
    platforms: [
        .iOS(.v18),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "YallaSplitCore",
            targets: ["YallaSplitCore"]
        )
    ],
    targets: [
        .target(
            name: "YallaSplitCore",
            path: "Sources/YallaSplitCore"
        ),
        .testTarget(
            name: "YallaSplitCoreTests",
            dependencies: ["YallaSplitCore"],
            path: "Tests/YallaSplitCoreTests"
        )
    ]
)
