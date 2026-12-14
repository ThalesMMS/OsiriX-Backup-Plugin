// swift-tools-version: 6.0
//
// The Swift package builds and tests the plugin's core (Sources/IsiXBackupCore),
// which does not depend on IsiXPluginKit. The .isixplugin bundle itself is built
// by IsiXBackup.xcodeproj (script/build.sh), which compiles the core and
// Sources/IsiXBackupPlugin into one module against the SDK in SDK/.
import PackageDescription

let package = Package(
    name: "IsiXBackup",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "IsiXBackupCore", targets: ["IsiXBackupCore"])
    ],
    targets: [
        .target(
            name: "IsiXBackupCore",
            path: "Sources/IsiXBackupCore"
        ),
        .testTarget(
            name: "IsiXBackupCoreTests",
            dependencies: ["IsiXBackupCore"],
            path: "Tests/IsiXBackupCoreTests",
            resources: [.copy("Fixtures")]
        )
    ]
)
