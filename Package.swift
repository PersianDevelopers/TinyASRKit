// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TinyASRKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "TinyASRKit", targets: ["TinyASRKit"])
    ],
    targets: [
        .binaryTarget(name: "CTinyASR", path: "Binaries/CTinyASR.xcframework"),
        .target(
            name: "TinyASRKit",
            dependencies: ["CTinyASR"],
            resources: [.copy("PrivacyInfo.xcprivacy")]
        ),
        .testTarget(
            name: "TinyASRKitTests",
            dependencies: ["TinyASRKit"],
            resources: [.copy("Clips")]
        ),
    ]
)
