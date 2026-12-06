// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "StatBar",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "CSMC",
            path: "Sources/CSMC",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "StatBar",
            dependencies: ["CSMC"],
            path: "Sources/StatBar",
            linkerSettings: [.linkedFramework("IOKit")]
        )
    ]
)
