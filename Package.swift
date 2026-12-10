// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FlowBlock",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "FlowBlockCore",
            targets: ["FlowBlockCore"]
        ),
        .executable(
            name: "FlowBlock",
            targets: ["FlowBlock"]
        )
    ],
    targets: [
        .target(
            name: "FlowBlockCore",
            path: "Sources/FlowBlockCore",
            linkerSettings: [
                .linkedFramework("EventKit"),
                .linkedFramework("Vision"),
                .linkedFramework("Security"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "FlowBlock",
            dependencies: ["FlowBlockCore"],
            path: "Sources/FlowBlock",
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("Charts"),
                .linkedFramework("Carbon"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("EventKit"),
                .linkedFramework("WebKit")
            ]
        ),
        .testTarget(
            name: "FlowBlockCoreTests",
            dependencies: ["FlowBlockCore"],
            path: "Tests/FlowBlockCoreTests"
        )
    ]
)
