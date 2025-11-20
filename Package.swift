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
                "Advanced",
                "Core/OsiriXBackup.swift",
                "Core/Plugin.swift",
                "Core/OsiriXAPI+Wrappers.swift",
                "OsiriXBackupController.swift"
            ],
            sources: [
                "Core/OsiriXBackupCore.swift",
                "Core/FindscuLocator.swift",
                "Core/StudyTransferPipeline.swift",
                "Core/ConfigurationValidator.swift",
                "Core/StorescuLocator.swift",
                "Core/DCMTKStudySender.swift",
                "Core/TransferErrorHandler.swift",
                "Core/AsyncProcessRunner.swift"
            ]
        ),
        .testTarget(
            name: "OsiriXBackupTests",
            dependencies: ["OsiriXBackupPlugin"],
            path: "Tests/OsiriXBackupTests"
        )
    ]
)
