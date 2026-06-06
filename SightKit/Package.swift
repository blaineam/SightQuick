// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SightKit",
    platforms: [
        .iOS(.v18),
        .macOS(.v14),
    ],
    products: [
        .library(name: "SightKit", targets: ["SightKit"]),
        .executable(name: "sqvendor", targets: ["sqvendor"]),
    ],
    targets: [
        .target(
            name: "SightKit",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .executableTarget(
            name: "sqvendor",
            dependencies: ["SightKit"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "SightKitTests",
            dependencies: ["SightKit"],
            resources: [
                .copy("Fixtures"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
