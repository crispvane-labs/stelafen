// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Stelafen",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "StelafenCore", targets: ["StelafenCore"]),
        .executable(name: "Stelafen", targets: ["Stelafen"])
    ],
    targets: [
        .target(
            name: "StelafenCore",
            path: "Sources/StelafenCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "Stelafen",
            dependencies: ["StelafenCore"],
            path: "Sources/Stelafen",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "StelafenTests",
            dependencies: ["StelafenCore"],
            path: "Tests/StelafenTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
