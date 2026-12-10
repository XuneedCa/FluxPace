// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FluxPace",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "FluxPaceCore",
            targets: ["FluxPaceCore"]
        ),
        .executable(
            name: "FluxPace",
            targets: ["FluxPace"]
        )
    ],
    targets: [
        .target(
            name: "FluxPaceCore",
            path: "Sources/FluxPaceCore",
            linkerSettings: [
                .linkedFramework("EventKit"),
                .linkedFramework("Vision"),
                .linkedFramework("Security"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "FluxPace",
            dependencies: ["FluxPaceCore"],
            path: "Sources/FluxPace",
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
            name: "FluxPaceCoreTests",
            dependencies: ["FluxPaceCore"],
            path: "Tests/FluxPaceCoreTests"
        )
    ]
)
