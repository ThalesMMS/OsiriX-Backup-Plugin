import Cocoa
import CoreData
import OsiriXAPI

struct BackupStudyRepository {
    /// Fetches pending studies from the active local DICOM database and returns their identifiers.
    /// 
    /// If no active local database is available or studies cannot be loaded, an empty array is returned.
    /// The fetch is executed on the main actor because OsiriX database access is main-thread bound.
    /// - Returns: An array of `PendingStudy` values for studies that have a non-empty `StudyInstanceUID`.
    func fetchPendingStudies() async -> [PendingStudy] {
        await MainActor.run {
            guard let database = DicomDatabase.activeLocalDatabase() else {
                NSLog("[OsiriXBackupController] Nenhum banco de dados ativo encontrado.")
                return []
            }

            guard let studies = database.objects(forEntity: "Study") as? [DicomStudy] else {
                NSLog("[OsiriXBackupController] Não foi possível carregar estudos do banco de dados.")
                return []
            }

            return studies.compactMap { study in
                guard let uid = study.studyInstanceUID, !uid.isEmpty else {
                    let identifier = study.objectID.uriRepresentation().absoluteString
                    NSLog("[OsiriXBackupController] Ignorando estudo sem StudyInstanceUID: %@", identifier)
                    return nil
                }
                return PendingStudy(objectID: study.objectID, studyUID: uid)
            }
        }
    }

    #if canImport(CoreData)
    /// Create a private-queue `NSManagedObjectContext` configured for transfer/write operations using the provided persistence object.
    /// 
    /// The returned context is either attached to the database's `persistentStoreCoordinator` or has its `parent` set to the database's `managedObjectContext`, with `mergePolicy` set to prefer the context's properties and the `undoManager` disabled.
    /// - Parameter database: An object representing the persistence stack; inspected via key-value lookup for `persistentStoreCoordinator` or `managedObjectContext`.
    /// - Returns: An `NSManagedObjectContext` configured for private-queue transfer operations, or `nil` if neither a persistent store coordinator nor a parent managed object context can be resolved.
    func makeTransferContext(from database: AnyObject) -> NSManagedObjectContext? {
        let chosenPolicy = NSMergeByPropertyObjectTrumpMergePolicy

        if let coordinator: NSPersistentStoreCoordinator = value(forKey: "persistentStoreCoordinator", in: database) {
            let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
            context.persistentStoreCoordinator = coordinator
            context.mergePolicy = chosenPolicy
            context.undoManager = nil
            return context
        }

        if let parentContext: NSManagedObjectContext = value(forKey: "managedObjectContext", in: database) {
            let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
            context.parent = parentContext
            context.mergePolicy = chosenPolicy
            context.undoManager = nil
            return context
        }

        let persistenceStoreURL: URL? =
            value(forKey: "persistentStoreURL", in: database) ??
            value(forKey: "storeURL", in: database)
        NSLog(
            "BackupStudyRepository: unresolved persistence-stack path: %@ (database=%@)",
            persistenceStoreURL?.absoluteString ?? "<unknown>",
            String(describing: type(of: database))
        )
        return nil
    }
    #endif
}
