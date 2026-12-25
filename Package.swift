// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ISSKit",
    platforms: [
        .macOS(.v14),
        .tvOS(.v17),
        .iOS(.v17),
        .watchOS(.v10),
        .visionOS(.v1),
    ],
    products: [
        .library(name: "ISSKit", targets: ["ISSKit"]),
    ],
    targets: [
        .target(name: "ISSKit"),
        .testTarget(
            name: "ISSKitTests",
            dependencies: ["ISSKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
