// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FCHMobileCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "FCHMobileCore",
            targets: ["FCHMobileCore"]
        ),
    ],
    targets: [
        .binaryTarget(
            name: "FCHEngineFFI",
            path: "../../Frameworks/FCHEngine.xcframework"
        ),
        .target(
            name: "FCHMobileCore",
            dependencies: ["FCHEngineFFI"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "FCHMobileCoreTests",
            dependencies: ["FCHMobileCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
