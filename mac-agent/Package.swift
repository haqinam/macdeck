// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacDeckAgent",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MacDeckAgent", targets: ["MacDeckAgent"])
    ],
    targets: [
        .executableTarget(
            name: "MacDeckAgent",
            path: "Sources/MacDeckAgent",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Network"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("VideoToolbox"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("ImageIO"),
                .linkedFramework("Combine"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "MacDeckAgentTests",
            dependencies: ["MacDeckAgent"],
            path: "Tests/MacDeckAgentTests"
        )
    ]
)
