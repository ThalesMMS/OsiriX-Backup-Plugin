// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OsiriXBackupPlugin",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .library(
            name: "OsiriXBackupPlugin",
            targets: ["OsiriXBackupPlugin"]
        )
    ],
    targets: [
        .target(
            name: "OsiriXBackupPlugin",
            path: "Sources/Swift",
            exclude: [
                "Controller",
                "Core/OsiriXBackup.swift",
                "Core/Plugin.swift",
                "Core/OsiriXAPI+Wrappers.swift",
                "OsiriXBackupController.swift"
            ]
        ),
        .testTarget(
            name: "OsiriXBackupTests",
            dependencies: ["OsiriXBackupPlugin"],
            path: "Tests"
        )
    ]
)
