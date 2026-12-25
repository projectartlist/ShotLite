// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ShotLite",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "ShotLite", targets: ["ShotLite"]),
        .executable(name: "ShotLiteOCR", targets: ["ShotLiteOCR"]),
        .library(name: "ShotLiteCore", targets: ["ShotLiteCore"]),
    ],
    targets: [
        .target(
            name: "ShotLiteCore",
            path: "Sources/ShotLiteCore",
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedFramework("Accelerate"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreText"),
                .linkedFramework("ImageIO"),
                .linkedFramework("Metal"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
        .executableTarget(
            name: "ShotLite",
            dependencies: ["ShotLiteCore"],
            path: "Sources/ShotLite",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
        .executableTarget(
            name: "ShotLiteOCR",
            path: "Sources/ShotLiteOCR",
            linkerSettings: [
                .linkedFramework("Vision"),
                .linkedFramework("ImageIO"),
                .linkedFramework("CoreGraphics"),
            ]
        ),
        .testTarget(
            name: "ShotLiteCoreTests",
            dependencies: ["ShotLiteCore"],
            path: "Tests/ShotLiteCoreTests"
        ),
    ]
)
