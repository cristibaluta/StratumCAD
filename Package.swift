// swift-tools-version: 5.9
import PackageDescription

// Layer order (spec "Architecture"): Geometry <- Model <- Solver / JSON <- Commands.
// None of these targets import a UI framework, so they build on macOS, iOS and Linux.
// Module names carry a `CAD` prefix to avoid clashing with generic names like `Model` or `JSON`;
// they all contribute to the single `CAD` namespace, and `StratumCAD` re-exports them.
var package = Package(
    name: "StratumCAD",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(name: "StratumCAD", targets: ["StratumCAD"])
    ],
    targets: [
        .target(name: "CADGeometry"),
        .target(name: "CADModel", dependencies: ["CADGeometry"]),
        .target(name: "CADSolver", dependencies: ["CADModel"]),
        .target(name: "CADJSON", dependencies: ["CADModel"]),
        .target(name: "CADCommands", dependencies: ["CADModel", "CADSolver", "CADJSON"]),
        .target(
            name: "StratumCAD",
            dependencies: ["CADGeometry", "CADModel", "CADSolver", "CADJSON", "CADCommands"]
        ),

        .testTarget(name: "CADGeometryTests", dependencies: ["CADGeometry"]),
        .testTarget(name: "CADModelTests", dependencies: ["CADModel", "CADGeometry"]),
        .testTarget(name: "StratumCADTests", dependencies: ["StratumCAD"])
    ]
)

// The demo app needs SwiftUI and Metal, so it exists on macOS only. The library targets above still
// build on Linux. Run it from Xcode (scheme StratumCADDemo) or with `swift run StratumCADDemo`.
#if os(macOS)
package.products.append(.executable(name: "StratumCADDemo", targets: ["StratumCADDemo"]))
package.targets.append(
    .executableTarget(
        name: "StratumCADDemo",
        dependencies: ["StratumCAD"],
        path: "Sources/StratumCADDemo",
        resources: [.process("Shaders.metal")]
    )
)
#endif
