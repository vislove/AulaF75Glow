// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AulaF75Glow",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AulaF75Glow", targets: ["AulaF75Glow"]),
    ],
    targets: [
        .executableTarget(
            name: "AulaF75Glow",
            path: "Sources/AulaF75Glow",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Accelerate"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("Network"),
                .linkedLibrary("sqlite3"),
            ]
        ),
    ]
)
