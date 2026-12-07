// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TFTOverlay",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "TFTDomain", targets: ["TFTDomain"]),
        .library(name: "VisionSensor", targets: ["VisionSensor"]),
        .executable(name: "TFTOverlayApp", targets: ["TFTOverlayApp"])
    ],
    targets: [
        .target(
            name: "TFTDomain",
            resources: [
                .copy("Resources/seed_snapshot.json"),
                .copy("Resources/set19_extras.json"),
                .copy("Resources/curated_playbooks.json"),
                .copy("Resources/tftacademy_seed.json")
            ]
        ),
        .target(
            name: "VisionSensor",
            dependencies: ["TFTDomain"]
        ),
        .executableTarget(
            name: "TFTOverlayApp",
            dependencies: ["TFTDomain", "VisionSensor"]
        ),
        .testTarget(
            name: "TFTDomainTests",
            dependencies: ["TFTDomain", "VisionSensor"]
        )
    ]
)
