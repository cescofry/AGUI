// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "AGUI",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "AGUI",
            targets: ["AGUI"]
        )
    ],
    targets: [
        .target(
            name: "AGUI"
        ),
        .testTarget(
            name: "AGUITests",
            dependencies: ["AGUI"]
        )
    ]
)
