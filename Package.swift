// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "StratumCAD",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(
            name: "StratumCAD",
            targets: ["StratumCAD"]
        ),
        .executable(
            name: "StratumCADDemo",
            targets: ["StratumCADDemo"]
        )
    ],
    targets: [
        .target(
            name: "StratumCAD"
        ),
        .executableTarget(
            name: "StratumCADDemo",
            dependencies: [
                "StratumCAD"
            ],
            resources: [
                .process("Sources/StratumCADDemo/Shaders.metal")
            ]
        ),
        .testTarget(
            name: "StratumCADTests",
            dependencies: [
                "StratumCAD"
            ]
        )
    ]
)
