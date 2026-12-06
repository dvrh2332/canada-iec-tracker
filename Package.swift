// swift-tools-version: 6.0
//
// The monitoring code, shared by the iPhone app and the cloud monitor.
//
//   IECCore      – reads the official IEC data, works out the pool status,
//                  and spots changes worth an alert. No UI, no Apple-only APIs,
//                  so it also builds on Linux (GitHub Actions).
//   iec-monitor  – the command-line tool GitHub Actions runs every 30 minutes.
//
// The iPhone app compiles the same IECCore source files directly (see
// IECTracker.xcodeproj), so there is only one parser to trust and test.
import PackageDescription

let package = Package(
    name: "IECMonitor",
    platforms: [.macOS(.v14), .iOS(.v18)],
    products: [
        .executable(name: "iec-monitor", targets: ["iec-monitor"]),
    ],
    targets: [
        .target(name: "IECCore", path: "Shared/IECCore"),
        .executableTarget(name: "iec-monitor", dependencies: ["IECCore"], path: "Monitor"),
        .testTarget(
            name: "IECCoreTests",
            dependencies: ["IECCore"],
            path: "Tests/IECCoreTests",
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
