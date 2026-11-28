// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "VBeep",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "VBeepCore", targets: ["VBeepCore"]),
        .executable(name: "VBeep", targets: ["VBeep"])
    ],
    targets: [
        .target(
            name: "VBeepCore"
        ),
        .executableTarget(
            name: "VBeep",
            dependencies: ["VBeepCore"]
        ),
        .executableTarget(
            name: "VBeepCoreChecks",
            dependencies: ["VBeepCore"],
            path: "Checks"
        )
    ]
)
