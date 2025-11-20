import Foundation
#if canImport(OsiriXAPI)
import OsiriXAPI
#endif

/// Errors that can occur during DICOM study transfer
public enum StudyTransferError: LocalizedError {
    case storescuNotFound
    case noImagesToTransfer
    case studyExportFailed(String)
    case storescuExecutionFailed(String)
    case partialTransfer(transferred: UInt, total: UInt)
    case temporaryDirectoryCreationFailed

    public var errorDescription: String? {
        switch self {
        case .storescuNotFound:
            return "Ferramenta storescu não encontrada. Instale o DCMTK para realizar transferências."
        case .noImagesToTransfer:
            return "Nenhuma imagem encontrada no estudo para transferir."
        case .studyExportFailed(let reason):
            return "Falha ao exportar estudo: \(reason)"
        case .storescuExecutionFailed(let reason):
            return "Falha ao executar storescu: \(reason)"
        case .partialTransfer(let transferred, let total):
            return "Transferência parcial: \(transferred) de \(total) imagens transferidas."
        case .temporaryDirectoryCreationFailed:
            return "Falha ao criar diretório temporário para exportação."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .storescuNotFound:
            return "Instale o DCMTK usando: brew install dcmtk"
        case .noImagesToTransfer:
            return "Verifique se o estudo contém imagens DICOM válidas."
        case .studyExportFailed:
            return "Verifique as permissões de disco e espaço disponível."
        case .storescuExecutionFailed:
            return "Verifique a conectividade de rede e as configurações do servidor DICOM."
        case .partialTransfer:
            return "Verifique a estabilidade da conexão de rede e tente novamente."
        case .temporaryDirectoryCreationFailed:
            return "Verifique as permissões de escrita no diretório temporário."
        }
    }
}

/// Real DICOM study sender using DCMTK storescu
public struct DCMTKStudySender: StudyTransferSending {
    private let storescu: StorescuLocator
    private let fileManager: FileManager
    private let processRunner: StorescuProcessRunning

    public init(
        storescu: StorescuLocator,
        fileManager: FileManager = .default,
        processRunner: StorescuProcessRunning = DefaultStorescuProcessRunner()
    ) {
        self.storescu = storescu
        self.fileManager = fileManager
        self.processRunner = processRunner
    }

    public func sendStudy(
        _ study: DicomStudy,
        using item: OsiriXTransferQueueItem,
        destination: StudyTransferDestination
    ) throws -> StudyTransferMetrics {
        // Resolve storescu path
        guard let storescuPath = storescu.resolve() else {
            throw StudyTransferError.storescuNotFound
        }

        // Get total image count
        let totalImages = UInt(OsiriXStudyTransferPipeline.estimatedImageCount(in: study))
        guard totalImages > 0 else {
            throw StudyTransferError.noImagesToTransfer
        }

        item.totalImages = totalImages
        item.transferredImages = 0

        // Create temporary directory for export
        let tempDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("OsiriXBackup_\(UUID().uuidString)", isDirectory: true)

        guard (try? fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)) != nil else {
            throw StudyTransferError.temporaryDirectoryCreationFailed
        }

        defer {
            // Clean up temporary directory
            try? fileManager.removeItem(at: tempDirectory)
        }

        // Export study to temporary directory
        let exportedFiles = try exportStudy(study, to: tempDirectory)
        guard !exportedFiles.isEmpty else {
            throw StudyTransferError.studyExportFailed("Nenhum arquivo foi exportado")
        }

        // Transfer files using storescu
        var transferredCount: UInt = 0
        var lastError: String?

        for (index, filePath) in exportedFiles.enumerated() {
            do {
                try transferFile(
                    filePath: filePath,
                    storescuPath: storescuPath,
                    destination: destination
                )
                transferredCount += 1
                item.transferredImages = transferredCount

                // Update progress
                let progress = Double(transferredCount) / Double(exportedFiles.count)
                NSLog("[DCMTKStudySender] Progresso: %.1f%% (%d/%d)", progress * 100, transferredCount, exportedFiles.count)
            } catch {
                lastError = error.localizedDescription
                NSLog("[DCMTKStudySender] Erro ao transferir arquivo %d/%d: %@", index + 1, exportedFiles.count, error.localizedDescription)

                // Continue transferring other files, but track the error
            }
        }

        // Check if we transferred all files
        if transferredCount < exportedFiles.count {
            if transferredCount == 0 {
                throw StudyTransferError.storescuExecutionFailed(lastError ?? "Falha desconhecida")
            } else {
                throw StudyTransferError.partialTransfer(transferred: transferredCount, total: UInt(exportedFiles.count))
            }
        }

        return StudyTransferMetrics(
            totalImages: UInt(exportedFiles.count),
            transferredImages: transferredCount,
            remoteHash: nil
        )
    }

    // MARK: - Private Helpers

    /// Exports a DICOM study to a directory
    /// - Parameters:
    ///   - study: The study to export
    ///   - directory: The destination directory
    /// - Returns: Array of exported file paths
    private func exportStudy(_ study: DicomStudy, to directory: URL) throws -> [String] {
        var exportedFiles: [String] = []

        #if canImport(OsiriXAPI)
        // Use OsiriX's native export functionality if available
        if let series = study.value(forKey: "series") as? NSSet {
            for seriesObj in series {
                guard let dicomSeries = seriesObj as? DicomSeries else { continue }

                if let images = dicomSeries.value(forKey: "images") as? NSSet {
                    for imageObj in images {
                        if let path = (imageObj as AnyObject).value(forKey: "completePath") as? String,
                           fileManager.fileExists(atPath: path) {
                            exportedFiles.append(path)
                        }
                    }
                }
            }
        }
        #else
        // Fallback: Try to get paths using reflection
        if let series = lookupValue(for: "series", in: study) as? [Any] {
            for seriesObj in series {
                if let images = lookupValue(for: "images", in: seriesObj) as? [Any] {
                    for imageObj in images {
                        if let path = lookupValue(for: "completePath", in: imageObj as AnyObject) as? String,
                           fileManager.fileExists(atPath: path) {
                            exportedFiles.append(path)
                        }
                    }
                }
            }
        }
        #endif

        return exportedFiles
    }

    /// Transfers a single DICOM file using storescu
    /// - Parameters:
    ///   - filePath: Path to the DICOM file
    ///   - storescuPath: Path to storescu executable
    ///   - destination: Destination server configuration
    private func transferFile(
        filePath: String,
        storescuPath: String,
        destination: StudyTransferDestination
    ) throws {
        let arguments = [
            "-v",                                           // Verbose mode
            "-aet", destination.callingAE,                  // Calling AE Title
            "-aec", destination.calledAE,                   // Called AE Title
            destination.host,                               // Host
            "\(destination.port)",                          // Port
            filePath                                        // File to transfer
        ]

        do {
            let output = try processRunner.run(path: storescuPath, arguments: arguments)
            NSLog("[DCMTKStudySender] storescu output: %@", output)
        } catch let error as StorescuProcessError {
            throw StudyTransferError.storescuExecutionFailed(error.localizedDescription)
        } catch {
            throw StudyTransferError.storescuExecutionFailed(error.localizedDescription)
        }
    }

    /// Helper to lookup values using reflection (fallback when OsiriXAPI is not available)
    private func lookupValue(for key: String, in object: AnyObject?) -> Any? {
        guard let object else { return nil }
        #if canImport(ObjectiveC)
        return (object as? NSObject)?.value(forKey: key)
        #else
        var mirror: Mirror? = Mirror(reflecting: object)
        while let current = mirror {
            for child in current.children where child.label == key {
                return child.value
            }
            mirror = current.superclassMirror
        }
        return nil
        #endif
    }
}

/// Factory for creating configured DCMTKStudySender instances
public struct DCMTKStudySenderFactory {
    /// Creates a DCMTKStudySender with default configuration
    /// - Parameter storescuPathProvider: Optional custom path provider for storescu
    /// - Returns: Configured DCMTKStudySender
    public static func create(
        storescuPathProvider: (() -> String?)? = nil,
        storescuCacheUpdater: ((String?) -> Void)? = nil
    ) -> DCMTKStudySender {
        let environment = StorescuLocator.Environment(
            fileManager: .default,
            processRunner: DefaultStorescuProcessRunner(),
            candidatePaths: [
                "/opt/homebrew/bin/storescu",
                "/usr/local/bin/storescu",
                "/opt/dcmtk/bin/storescu",
                "/usr/bin/storescu"
            ],
            cachedPathProvider: storescuPathProvider ?? { nil },
            updateCachedPath: storescuCacheUpdater ?? { _ in },
            bundledExecutablePath: { nil }
        )

        let locator = StorescuLocator(environment: environment)
        return DCMTKStudySender(storescu: locator)
    }
}
