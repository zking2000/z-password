// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "z-password",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "ZPasswordCore",
            targets: ["ZPasswordCore"]
        ),
        .executable(
            name: "z-password",
            targets: ["ZPasswordApp"]
        ),
        .executable(
            name: "zp",
            targets: ["ZPasswordCLI"]
        )
    ],
    targets: [
        .target(
            name: "ZPasswordCore",
            path: "Sources/ZPasswordCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "ZPasswordApp",
            dependencies: ["ZPasswordCore"],
            path: "Sources/ZPasswordApp",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "ZPasswordCLI",
            dependencies: ["ZPasswordCore"],
            path: "Sources/ZPasswordCLI",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "ZPasswordCoreTests",
            dependencies: ["ZPasswordCore"],
            path: "Tests/ZPasswordCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
