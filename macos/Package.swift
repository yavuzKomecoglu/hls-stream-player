// swift-tools-version:6.0

import PackageDescription

let package = Package(
    name: "HLSStreamPlayer",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .executable(name: "HLSStreamPlayer", targets: ["HLSStreamPlayer"]),
        .library(name: "StreamCore", targets: ["StreamCore"]),
    ],
    targets: [
        // VLCKit 4 (libVLC) — plays every stream type playlist providers use (HLS, raw MPEG-TS, MKV, AC3, HEVC...).
        // Shared with the iOS app; fetched by scripts/fetch-vlckit.sh (macOS + iOS slices only).
        .binaryTarget(name: "VLCKit", path: "Vendor/VLCKit.xcframework"),
        // Platform-independent playlist logic (parser, classification, series grouping, storage models).
        .target(name: "StreamCore"),
        .executableTarget(
            name: "HLSStreamPlayer",
            dependencies: ["StreamCore", "VLCKit"],
            linkerSettings: [
                .linkedLibrary("iconv"),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(name: "StreamCoreTests", dependencies: ["StreamCore"]),
    ],
    swiftLanguageModes: [.v5]
)
