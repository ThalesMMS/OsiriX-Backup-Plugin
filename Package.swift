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
            ],
            sources: [
                "Advanced/AdvancedBackupTypes.swift",
                "Advanced/BackupHistoryModels.swift",
                "Advanced/BackupScheduler.swift",
                "Advanced/CompressionEngine.swift",
                "Advanced/DeduplicationEngine.swift",
                "Advanced/IncrementalBackupManager.swift",
                "Advanced/OsiriXBackupAdvanced.swift",
                "Advanced/RealtimeMonitor.swift",
                "Core/OsiriXBackupCore.swift",
                "Core/FindscuLocator.swift",
                "Core/StudyTransferPipeline.swift",
                "Core/ConfigurationValidator.swift",
                "Core/ValueLookup.swift",
                "Core/StorescuLocator.swift",
                "Core/DCMTKStudySender.swift",
                "Core/TransferErrorHandler.swift",
                "Core/AsyncProcessRunner.swift"
            ]
        ),
        .testTarget(
            name: "OsiriXBackupTests",
            dependencies: ["OsiriXBackupPlugin"],
            path: ".",
            sources: [
                "Sources/Swift/Controller/BackupSettingsManager.swift",
                "Sources/Swift/Controller/BackupState.swift",
                "Sources/Swift/Controller/TransferHelpers.swift",
                "Tests/OsiriXBackupTests/TestDoubles/PackageAliases.swift",
                "Tests/OsiriXBackupTests/TestDoubles/MockDicomTypes.swift",
                "Tests/OsiriXBackupTests/TestDoubles/StorescuMocks.swift",
                "Tests/OsiriXBackupTests/AsyncProcessRunnerTests.swift",
                "Tests/OsiriXBackupTests/BackupSettingsManagerTests.swift",
                "Tests/OsiriXBackupTests/BackupStateConcurrencyTests.swift",
                "Tests/OsiriXBackupTests/ConfigurationValidatorTests.swift",
                "Tests/OsiriXBackupTests/CronExpressionTests.swift",
                "Tests/OsiriXBackupTests/DCMTKStudySenderTests.swift",
                "Tests/OsiriXBackupTests/RemoteStudyCheckerTests.swift",
                "Tests/OsiriXBackupTests/BackupHistoryModelsTests.swift",
                "Tests/OsiriXBackupTests/BackupSchedulerTests.swift",
                "Tests/OsiriXBackupTests/CompressionEngineTests.swift",
                "Tests/OsiriXBackupTests/DeduplicationEngineTests.swift",
                "Tests/OsiriXBackupTests/RealtimeMonitorTests.swift",
                "Tests/OsiriXBackupTests/DocumentationContentTests.swift",
                "Tests/OsiriXBackupPluginTests/FindscuLocatorTests.swift",
                "Tests/OsiriXBackupPluginTests/OsiriXBackupCoreTests.swift",
                "Tests/OsiriXBackupPluginTests/OsiriXStudyTransferPipelineTests.swift"
            ]
        )
    ]
)