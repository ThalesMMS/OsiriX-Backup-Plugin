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

        // Discover existing image files for transfer
        let exportedFiles = try exportStudy(study)
        guard !exportedFiles.isEmpty else {
            throw StudyTransferError.studyExportFailed("Nenhum arquivo foi exportado")
        }
        guard UInt(exportedFiles.count) == totalImages else {
            throw StudyTransferError.studyExportFailed("Exportação incompleta: \(exportedFiles.count) de \(totalImages) arquivos localizados")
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

    /// Collects filesystem paths of exported DICOM images for a study.
    /// 
    /// Attempts to read the study's series and images (using OsiriX APIs when available or a reflection fallback)
    /// and validates every image exposes an existing file path.
    /// - Parameter study: The `DicomStudy` to enumerate for exported image files.
    /// - Returns: An array of filesystem paths (`[String]`) for DICOM files that were found to exist.
    private func exportStudy(_ study: DicomStudy) throws -> [String] {
        let imageObjects = try imageObjects(in: study)
        var exportedFiles: [String] = []

        for (index, imageObj) in imageObjects.enumerated() {
            guard let path = lookupValue(for: "completePath", in: imageObj) as? String,
                  !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw StudyTransferError.studyExportFailed("Imagem \(index + 1) sem completePath válido")
            }

            guard fileManager.fileExists(atPath: path) else {
                throw StudyTransferError.studyExportFailed("Arquivo DICOM não encontrado: \(path)")
            }

            exportedFiles.append(path)
        }

        return exportedFiles
    }

    private func imageObjects(in study: DicomStudy) throws -> [Any] {
        guard let seriesCollection = collectionValues(forKey: "series", in: study) else {
            throw StudyTransferError.studyExportFailed("Estudo sem coleção de séries legível")
        }

        var imageObjects: [Any] = []
        for (seriesIndex, seriesObj) in seriesCollection.enumerated() {
            guard let images = collectionValues(forKey: "images", in: seriesObj) else {
                throw StudyTransferError.studyExportFailed("Série \(seriesIndex + 1) sem coleção de imagens legível")
            }
            imageObjects.append(contentsOf: images)
        }

        return imageObjects
    }

    private func collectionValues(forKey key: String, in object: Any) -> [Any]? {
        guard let value = lookupValue(for: key, in: object) else { return nil }
        if let array = value as? [Any] {
            return array
        }
        if let nsArray = value as? NSArray {
            return nsArray.map { $0 }
        }
        if let set = value as? NSSet {
            return set.allObjects
        }
        if let orderedSet = value as? NSOrderedSet {
            return orderedSet.array
        }
        return nil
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
    private func lookupValue(for key: String, in object: Any?) -> Any? {
        OsiriXBackupPlugin.lookupValue(forKey: key, in: object)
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
