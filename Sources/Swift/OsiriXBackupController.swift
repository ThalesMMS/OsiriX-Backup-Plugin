import Cocoa
import CoreData
import OsiriXAPI

private let maxSimultaneousTransfers = 2

final class OsiriXBackupController: NSObject {
    @IBOutlet weak var configWindow: NSWindow?

    private weak var hostField: NSTextField?
    private weak var portField: NSTextField?
    private weak var aeDestinationField: NSTextField?
    private weak var aeTitleField: NSTextField?
    private weak var skipVerificationCheckbox: NSButton?
    private weak var simpleVerificationCheckbox: NSButton?
    private weak var progressIndicator: NSProgressIndicator?
    private weak var statusLabel: NSTextField?
    private weak var startBackupButton: NSButton?
    private weak var pauseBackupButton: NSButton?
    private weak var stopBackupButton: NSButton?
    private weak var closeWindowButton: NSButton?

    private weak var pluginFilter: PluginFilter?
    private let workerQueue = DispatchQueue(label: "com.osirix.backup.worker", qos: .userInitiated)
    private let transferQueue = DispatchQueue(label: "com.osirix.backup.transfer", qos: .userInitiated, attributes: .concurrent)
    private var transferPipeline: OsiriXStudyTransferPipeline
    private let backupStateManager = BackupStateManager()
    private let settingsManager = BackupSettingsManager()
    private let settingsQueue = DispatchQueue(label: "com.osirix.backup.settings")
    private let studyRepository = BackupStudyRepository()

    private var backupTimer: DispatchSourceTimer?
    private var settings = BackupSettings()
    private var activeBackupSettings: BackupSettings?

    init(
        pluginFilter: PluginFilter,
        transferPipeline: OsiriXStudyTransferPipeline? = nil
    ) {
        self.pluginFilter = pluginFilter
        self.transferPipeline = transferPipeline ?? OsiriXStudyTransferPipeline()
        super.init()

        if transferPipeline == nil {
            self.transferPipeline = createDefaultTransferPipeline()
        }
    }

    deinit {
        stopTimer()
    }

    private lazy var findscuLocator: FindscuLocator = {
        let environment = FindscuLocator.Environment(
            fileManager: FileManager.default,
            processRunner: DefaultFindscuProcessRunner(),
            candidatePaths: [
                "/opt/homebrew/bin/findscu",
                "/usr/local/bin/findscu",
                "/opt/dcmtk/bin/findscu",
                "/usr/bin/findscu"
            ],
            cachedPathProvider: { [weak self] in
                guard let self else { return nil }
                return self.readSettings().findscuPath
            },
            updateCachedPath: { [weak self] path in
                guard let self else { return }
                self.updateSettings {
                    $0.findscuPath = path
                    self.settingsManager.updateFindscuPath(path)
                }
            },
            bundledExecutablePath: { [weak self] in
                guard let self else { return nil }
                return TransferHelpers.bundledFindscuPath(in: self.resourceBundle)
            }
        )
        return FindscuLocator(environment: environment)
    }()

    private lazy var storescuLocator: StorescuLocator = {
        let environment = StorescuLocator.Environment(
            fileManager: FileManager.default,
            processRunner: DefaultStorescuProcessRunner(),
            candidatePaths: [
                "/opt/homebrew/bin/storescu",
                "/usr/local/bin/storescu",
                "/opt/dcmtk/bin/storescu",
                "/usr/bin/storescu"
            ],
            cachedPathProvider: { [weak self] in
                guard let self else { return nil }
                return self.readSettings().storescuPath
            },
            updateCachedPath: { [weak self] path in
                guard let self else { return }
                self.updateSettings {
                    $0.storescuPath = path
                    self.settingsManager.updateStorescuPath(path)
                }
            },
            bundledExecutablePath: { [weak self] in
                guard let self else { return nil }
                return TransferHelpers.bundledStorescuPath(in: self.resourceBundle)
            }
        )
        return StorescuLocator(environment: environment)
    }()

    private var resourceBundle: Bundle {
        if let pluginFilter {
            return Bundle(for: type(of: pluginFilter))
        }
        return Bundle(for: OsiriXBackupController.self)
    }

    private var settingsBindings: BackupSettingsUIBindings {
        BackupSettingsUIBindings(
            hostField: hostField,
            portField: portField,
            aeDestinationField: aeDestinationField,
            aeTitleField: aeTitleField,
            skipVerificationCheckbox: skipVerificationCheckbox,
            simpleVerificationCheckbox: simpleVerificationCheckbox
        )
    }

    private var windowActions: BackupWindowActions {
        BackupWindowActions(
            start: #selector(startBackup(_:)),
            pause: #selector(pauseBackup(_:)),
            stop: #selector(stopBackup(_:)),
            close: #selector(closeWindow(_:))
        )
    }

    /// Resets the runtime backup state to defaults and ensures the configuration window is loaded.
    /// 
    /// This clears pending and active transfers, removes all retry counts, resets completed and total study counts, clears the failure flag, and sets running/paused flags to false. After updating state, it ensures the configuration window has been loaded.
    func initializePlugin() {
        workerQueue.async { [weak self] in
            self?.updateState { state in
                state.pendingStudies.removeAll()
                state.activeTransfers.removeAll()
                state.retryCounts.removeAll()
                state.completedCount = 0
                state.totalStudyCount = 0
                state.hadTransferFailures = false
                state.isBackupRunning = false
                state.isBackupPaused = false
            }
        }

        let loadWindow = { [weak self] in
            self?.ensureWindowLoaded()
        }
        if Thread.isMainThread {
            loadWindow()
        } else {
            DispatchQueue.main.async(execute: loadWindow)
        }
        NSLog("[OsiriXBackupController] Swift backup controller initialized")
    }

    /// Responds to a menu selection by presenting the backup configuration window and optionally starting a backup.
    /// - Parameters:
    ///   - menuName: The selected menu item's title. If `menuName` is `"Iniciar Backup DICOM"`, the configuration window is shown and a backup is started. If `menuName` is `"Configurações de Backup"`, the configuration window is shown. A `nil` value is ignored.
    func handleMenuSelection(_ menuName: String?) {
        guard let menuName else { return }
        ensureWindowLoaded()

        switch menuName {
        case "Iniciar Backup DICOM":
            configWindow?.makeKeyAndOrderFront(self)
            startBackup(nil)
        case "Configurações de Backup":
            configWindow?.makeKeyAndOrderFront(self)
        default:
            break
        }
    }

    /// Constructs a default transfer pipeline for sending studies.
    /// 
    /// The pipeline is configured with a new transfer queue, a `DCMTKStudySender` backed by `storescuLocator`,
    /// and a `DefaultStudyIntegrityValidator`.
    /// - Returns: An `OsiriXStudyTransferPipeline` ready for performing study transfers.
    private func createDefaultTransferPipeline() -> OsiriXStudyTransferPipeline {
        let sender = DCMTKStudySender(storescu: storescuLocator)
        return OsiriXStudyTransferPipeline(
            queue: OsiriXTransferQueue(),
            sender: sender,
            integrityValidator: DefaultStudyIntegrityValidator()
        )
    }

    /// Starts a backup run using the current UI settings: validates configuration, resolves the `findscu` executable when verification is required, persists and snapshots active settings, initializes runtime backup state, loads pending studies, and begins the periodic transfer timer if there are studies to send; if no pending studies are found the backup is finalized immediately.
    /// 
    /// This action may return early without starting a run if validation fails, the required `findscu` executable cannot be resolved (an alert is presented), or a backup is already in progress.
    @IBAction func startBackup(_ sender: Any?) {
        ensureWindowLoaded()
        captureSettingsFromUI()

        guard validateConfiguration() else { return }

        var settingsSnapshot = readSettings()
        if !settingsSnapshot.skipVerification {
            let findscuPath = resolveFindscuPath()
            updateSettings { $0.findscuPath = findscuPath }
            settingsSnapshot = readSettings()
            guard settingsSnapshot.findscuPath != nil else {
                settingsManager.presentFindscuMissingAlert()
                return
            }
        }

        guard !isBackupRunning() else {
            configWindow?.makeKeyAndOrderFront(self)
            return
        }

        updateState { state in
            state.isBackupRunning = true
            state.isBackupPaused = false
            state.hadTransferFailures = false
        }
        updateButtonsForRunningState()
        updateStatus("Preparando estudos para envio...")
        persistSettings()
        setActiveBackupSettings(settingsSnapshot)

        Task { [weak self] in
            guard let self else { return }

            let studies = await self.studyRepository.fetchPendingStudies()
            self.workerQueue.async { [weak self] in
                guard let self else { return }

                let fetchOutcome = self.updateState { state -> (stillRunning: Bool, hasPending: Bool) in
                    guard state.isBackupRunning else { return (false, false) }
                    state.pendingStudies = studies
                    state.totalStudyCount = studies.count
                    state.completedCount = 0
                    state.retryCounts.removeAll()
                    return (true, !state.pendingStudies.isEmpty)
                }
                guard fetchOutcome.stillRunning else { return }

                DispatchQueue.main.async {
                    self.progressIndicator?.doubleValue = 0.0
                    self.progressIndicator?.maxValue = 100.0
                }

                if fetchOutcome.hasPending {
                    self.startTimer()
                } else {
                    self.finishBackup(interrupted: false)
                }
            }
        }
    }

    /// Toggles the pause/resume state of the currently running backup and updates the UI and status label.
    /// - Note: If no backup is running, the method returns without side effects.
    @IBAction func pauseBackup(_ sender: Any?) {
        guard isBackupRunning() else { return }

        let isPaused = updateState { state -> Bool in
            guard state.isBackupRunning else { return state.isBackupPaused }
            state.isBackupPaused.toggle()
            return state.isBackupPaused
        }

        updateButtonsForRunningState()
        updateStatus(isPaused ? "Backup pausado." : "Retomando backup...")
    }

    @IBAction func stopBackup(_ sender: Any?) {
        guard isBackupRunning() else { return }

        workerQueue.async { [weak self] in
            self?.finishBackup(interrupted: true)
        }
    }

    /// Hides the backup configuration window if it is currently loaded.
    @IBAction func closeWindow(_ sender: Any?) {
        configWindow?.orderOut(sender)
    }

    /// Ensures the configuration window and its UI bindings are available.
    /// 
    /// Attempts to load the "Settings" nib from the controller's resource bundle and configure the window; if nib loading fails, constructs the configuration window programmatically and applies its bindings. Persisted settings are applied only when the window is first created so existing field edits are not overwritten.
    private func ensureWindowLoaded() {
        var didCreateWindow = false
        if configWindow == nil {
            let bundle = resourceBundle
            if bundle.loadNibNamed("Settings", owner: self, topLevelObjects: nil) {
                configureWindowInterface()
            } else {
                NSLog("[OsiriXBackupController] Failed to load Settings.xib. Building window programmatically.")
                let built = BackupWindowBuilder.buildWindowProgrammatically(target: self, actions: windowActions)
                configWindow = built.window
                applyWindowBindings(built.bindings)
            }
            didCreateWindow = true
        }

        if didCreateWindow {
            loadSettings()
        }
    }

    /// Ensures the configuration window exists, configures its title, size, and position, and applies UI bindings to this controller.
    /// If the window has not been created yet, builds it programmatically and attaches the bindings; otherwise builds and applies the interface into the existing window.
    private func configureWindowInterface() {
        guard let window = configWindow else {
            let built = BackupWindowBuilder.buildWindowProgrammatically(target: self, actions: windowActions)
            configWindow = built.window
            applyWindowBindings(built.bindings)
            return
        }

        window.title = "Configuração de Backup DICOM"
        window.setContentSize(NSSize(width: 500, height: 400))
        window.center()
        applyWindowBindings(BackupWindowBuilder.buildInterface(in: window, target: self, actions: windowActions))
    }

    /// Assigns UI control references from the given `BackupWindowBindings` to the controller's outlet properties.
    /// - Parameters:
    ///   - bindings: A container of UI controls produced by the window builder; its values are stored into the controller's weak outlet properties.
    private func applyWindowBindings(_ bindings: BackupWindowBindings) {
        hostField = bindings.hostField
        portField = bindings.portField
        aeDestinationField = bindings.aeDestinationField
        aeTitleField = bindings.aeTitleField
        skipVerificationCheckbox = bindings.skipVerificationCheckbox
        simpleVerificationCheckbox = bindings.simpleVerificationCheckbox
        progressIndicator = bindings.progressIndicator
        statusLabel = bindings.statusLabel
        startBackupButton = bindings.startBackupButton
        pauseBackupButton = bindings.pauseBackupButton
        stopBackupButton = bindings.stopBackupButton
        closeWindowButton = bindings.closeWindowButton
    }

    /// Loads persisted backup settings from the settings manager, updates the controller's stored settings, and applies them to the UI bindings.
    private func loadSettings() {
        let loadedSettings = settingsManager.loadSettings()
        updateSettings { $0 = loadedSettings }
        settingsManager.apply(loadedSettings, to: settingsBindings)
    }

    /// Captures current configuration values from the UI and updates the controller's stored settings.
    /// 
    /// If UI capture fails or is incomplete, the existing stored settings are used as a fallback.
    private func captureSettingsFromUI() {
        let capturedSettings = settingsManager.captureSettingsFromUI(settingsBindings, fallback: readSettings())
        updateSettings { $0 = capturedSettings }
    }

    /// Persist the controller's current backup settings to permanent storage.
    /// 
    /// Captures the current in-memory settings snapshot and asks the settings manager to save them.
    private func persistSettings() {
        settingsManager.persistSettings(readSettings())
    }

    /// Validates the current backup configuration stored in the controller.
    /// - Returns: `true` if the configuration is valid, `false` otherwise.
    private func validateConfiguration() -> Bool {
        settingsManager.validateConfiguration(readSettings())
    }

    /// Starts a periodic timer that triggers queue processing every two seconds and updates the UI to reflect the running backup state.
    /// 
    /// Cancels any existing timer before creating and scheduling a new one. The timer fires on the `workerQueue` and invokes `processQueue()`. UI updates to pause, stop, start and close buttons are applied on the main queue.
    private func startTimer() {
        stopTimer()

        let timer = DispatchSource.makeTimerSource(queue: workerQueue)
        timer.schedule(deadline: .now(), repeating: .seconds(2))
        timer.setEventHandler { [weak self] in
            self?.processQueue()
        }
        timer.resume()
        backupTimer = timer

        DispatchQueue.main.async { [weak self] in
            self?.pauseBackupButton?.isEnabled = true
            self?.pauseBackupButton?.isHidden = false
            self?.stopBackupButton?.isEnabled = true
            self?.stopBackupButton?.isHidden = false
            self?.startBackupButton?.isEnabled = false
            self?.closeWindowButton?.isHidden = true
        }
    }

    /// Cancels the periodic backup timer and clears its reference.
    /// 
    /// If a timer is active, it is cancelled to stop future scheduled events and the stored `backupTimer` is set to `nil`.
    private func stopTimer() {
        backupTimer?.cancel()
        backupTimer = nil
    }

    /// Processes the backup work queue and either idles, finalizes the backup, or starts sending the next study.
    /// 
    /// This function atomically inspects and updates runtime backup state to decide one of three actions:
    /// - idle: do nothing if the backup is not running, paused, or concurrency limits are reached;
    /// - finish: call `finishBackup(interrupted:)` when there are no pending or active transfers; or
    /// - study: remove the next pending study, mark it active, update the status label, and dispatch a transfer task.
    /// 
    /// When dispatching a transfer task, the transfer is executed on `transferQueue` and its completion is handled on `workerQueue` via `handleTransferCompletion(for:success:)`.
    private func processQueue() {
        let decision = updateState { state -> QueueDecision in
            guard state.isBackupRunning, !state.isBackupPaused else { return .idle }
            guard state.activeTransfers.count < maxSimultaneousTransfers else { return .idle }

            if state.pendingStudies.isEmpty {
                return state.activeTransfers.isEmpty ? .finish : .idle
            }

            let study = state.pendingStudies.removeFirst()
            state.activeTransfers.insert(study.studyUID)
            return .study(study)
        }

        switch decision {
        case .idle:
            return
        case .finish:
            finishBackup(interrupted: false)
        case .study(let study):
            let studyUID = study.studyUID
            let settingsSnapshot = activeSettingsSnapshot()

            updateStatus("Enviando estudo \(studyUID)...")

            transferQueue.async { [weak self] in
                guard let self else { return }
                autoreleasepool {
                    let success = self.performTransfer(
                        for: study.objectID,
                        studyUID: studyUID,
                        settings: settingsSnapshot
                    )
                    self.workerQueue.async {
                        self.handleTransferCompletion(for: study, success: success)
                    }
                }
            }
        }
    }

    /// Updates backup state after a transfer finishes, handling success, retry scheduling, persistent failures, progress update, and finalization.
    /// - Parameters:
    ///   - study: The pending study whose transfer completed; used to remove from active transfers and (on retry) requeue into pending studies.
    ///   - success: `true` if the transfer succeeded, `false` if it failed (failure increments per-study attempt count and may trigger retry or a persistent-failure alert).
    private func handleTransferCompletion(for study: PendingStudy, success: Bool) {
        let outcome = updateState { state -> (shouldContinue: Bool, shouldFinish: Bool) in
            guard state.isBackupRunning else {
                state.activeTransfers.remove(study.studyUID)
                return (false, false)
            }

            state.activeTransfers.remove(study.studyUID)

            if success {
                state.completedCount += 1
                state.retryCounts.removeValue(forKey: study.studyUID)
            } else {
                let attempts = state.retryCounts[study.studyUID, default: 0] + 1
                state.retryCounts[study.studyUID] = attempts
                if attempts < 3 {
                    state.pendingStudies.append(study)
                    NSLog("[OsiriXBackupController] Tentativa %d de 3 falhou para estudo %@. Reagendando...", attempts, study.studyUID)
                } else {
                    state.completedCount += 1
                    state.hadTransferFailures = true
                    NSLog("[OsiriXBackupController] Falha persistente ao enviar estudo %@. Ignorando após 3 tentativas.", study.studyUID)

                    DispatchQueue.main.async {
                        let errorType = TransferErrorType.unknown("Falha após 3 tentativas de transferência")
                        TransferErrorHandler.presentError(errorType, studyUID: study.studyUID)
                    }
                }
            }

            let shouldFinish = state.pendingStudies.isEmpty && state.activeTransfers.isEmpty
            return (true, shouldFinish)
        }

        guard outcome.shouldContinue else { return }

        updateProgress()

        if outcome.shouldFinish {
            finishBackup(interrupted: false)
        }
    }

    /// Finalizes the current backup run, restores controller state, and updates the UI with a summary.
    /// 
    /// Stops the backup timer, clears in-memory runtime backup state (pending/active transfers, retry counts, and progress counters), clears the active backup settings snapshot, and updates UI controls and the status label to reflect completion. The displayed status summary distinguishes an interrupted run and runs that ended with transfer failures.
    /// - Parameter interrupted: When `true`, the run is treated as interrupted and the status summary reflects interruption; when `false`, the summary reflects success or failures based on completed transfer state.
    private func finishBackup(interrupted: Bool) {
        stopTimer()
        let summary = readState { state in
            if interrupted {
                return "Backup interrompido."
            } else if state.hadTransferFailures {
                return "Backup finalizado com pendências."
            } else if state.pendingStudies.isEmpty && state.activeTransfers.isEmpty {
                return "Backup finalizado com sucesso!"
            } else {
                return "Backup finalizado com pendências."
            }
        }

        updateState { state in
            state.isBackupRunning = false
            state.isBackupPaused = false
            state.pendingStudies.removeAll()
            state.activeTransfers.removeAll()
            state.retryCounts.removeAll()
            state.totalStudyCount = 0
            state.completedCount = 0
            state.hadTransferFailures = false
        }
        setActiveBackupSettings(nil)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.statusLabel?.stringValue = "Status: \(summary)"
            self.pauseBackupButton?.isEnabled = false
            self.pauseBackupButton?.isHidden = true
            self.pauseBackupButton?.title = "Pausar"
            self.stopBackupButton?.isEnabled = false
            self.stopBackupButton?.isHidden = true
            self.startBackupButton?.isEnabled = true
            self.startBackupButton?.title = "Iniciar Backup"
            self.closeWindowButton?.isHidden = false
            self.hostField?.isEnabled = true
            self.portField?.isEnabled = true
            self.aeDestinationField?.isEnabled = true
            self.aeTitleField?.isEnabled = true
            self.skipVerificationCheckbox?.isEnabled = true
            self.simpleVerificationCheckbox?.isEnabled = true
        }

        updateButtonsForRunningState()
    }

    /// Update UI controls to reflect the current backup running and paused state.
    /// 
    /// When a backup is running, the start button is relabeled to "Backup em andamento" and disabled, input fields and verification checkboxes are disabled, the pause and stop buttons are shown while the close button is hidden, and the pause button title is set to "Retomar" if paused or "Pausar" otherwise. When no backup is running, the start button is labeled "Iniciar Backup" and enabled, the pause and stop buttons are hidden, and the close button is shown.
    /// 
    /// Updates are applied on the main thread.
    private func updateButtonsForRunningState() {
        let snapshot = readState { state in
            (state.isBackupRunning, state.isBackupPaused)
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if snapshot.0 {
                self.startBackupButton?.title = "Backup em andamento"
                self.startBackupButton?.isEnabled = false
                self.pauseBackupButton?.isHidden = false
                self.stopBackupButton?.isHidden = false
                self.closeWindowButton?.isHidden = true
                self.hostField?.isEnabled = false
                self.portField?.isEnabled = false
                self.aeDestinationField?.isEnabled = false
                self.aeTitleField?.isEnabled = false
                self.skipVerificationCheckbox?.isEnabled = false
                self.simpleVerificationCheckbox?.isEnabled = false
                self.pauseBackupButton?.title = snapshot.1 ? "Retomar" : "Pausar"
            } else {
                self.startBackupButton?.title = "Iniciar Backup"
                self.startBackupButton?.isEnabled = true
                self.pauseBackupButton?.isHidden = true
                self.stopBackupButton?.isHidden = true
                self.closeWindowButton?.isHidden = false
            }
        }
    }

    /// Updates the UI to reflect current backup progress.
    /// 
    /// Reads the completed and total study counts, computes the completion percentage, and updates the progress indicator and status label on the main thread. The status label displays "Status: X de Y estudos sincronizados".
    private func updateProgress() {
        let (completed, total) = readState { state in
            (state.completedCount, state.totalStudyCount)
        }
        let percentage: Double = total == 0 ? 0 : (Double(completed) / Double(total)) * 100.0

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.progressIndicator?.doubleValue = percentage
            self.statusLabel?.stringValue = "Status: \(completed) de \(total) estudos sincronizados"
        }
    }

    /// Updates the controller's status label to display the provided message.
    /// - Parameter message: The text to append after the "Status: " prefix in the status label; the update is performed on the main thread.
    private func updateStatus(_ message: String) {
        let updateBlock: () -> Void = { [weak self] in
            self?.statusLabel?.stringValue = "Status: \(message)"
        }

        if Thread.isMainThread {
            updateBlock()
        } else {
            DispatchQueue.main.async(execute: updateBlock)
        }
    }

    /// Perform the DICOM transfer of a local study to the destination configured in `settings`.
    /// - Parameters:
    ///   - studyID: The Core Data `NSManagedObjectID` identifying the local study to send.
    ///   - studyUID: The DICOM Study Instance UID of the study.
    ///   - settings: Backup settings used to configure destination and verification behavior.
    /// - Returns: `true` if the study was transferred successfully, `false` otherwise.
    private func performTransfer(
        for studyID: NSManagedObjectID,
        studyUID: String,
        settings: BackupSettings
    ) -> Bool {
        let destination = StudyTransferDestination(
            host: settings.hostAddress,
            port: settings.portNumber,
            callingAE: settings.aeTitle,
            calledAE: settings.aeDestination
        )

        let verificationMode: TransferVerificationMode
        if settings.skipVerification {
            verificationMode = .skip
        } else {
            let remoteStudyChecker = makeRemoteStudyChecker(settings: settings)
            if settings.useSimpleVerification {
                verificationMode = .simple {
                    remoteStudyChecker.studyExistsWithCountCheck(studyUID: studyUID)
                }
            } else {
                verificationMode = .advanced {
                    remoteStudyChecker.studyExistsOnDestination(studyUID: studyUID)
                }
            }
        }

        #if canImport(CoreData)
        guard let database = DicomDatabase.activeLocalDatabase() else {
            NSLog("[OsiriXBackupController] Não foi possível localizar o banco de dados ativo para o estudo %@.", studyUID)
            return false
        }

        guard let transferContext = studyRepository.makeTransferContext(from: database) else {
            NSLog("[OsiriXBackupController] Não foi possível criar um contexto de transferência para o estudo %@.", studyUID)
            return false
        }

        var transferSuccess = false
        var didAttemptTransfer = false

        transferContext.performAndWait {
            do {
                guard let study = try transferContext.existingObject(with: studyID) as? DicomStudy else {
                    NSLog("[OsiriXBackupController] Não foi possível localizar o estudo %@ para envio.", studyUID)
                    return
                }

                let outcome = transferPipeline.performTransfer(
                    study: study,
                    studyUID: studyUID,
                    destination: destination,
                    verification: verificationMode
                )

                transferSuccess = outcome.success
                didAttemptTransfer = true
            } catch {
                NSLog("[OsiriXBackupController] Erro ao buscar o estudo %@: %@", studyUID, String(describing: error))
            }
        }

        if !didAttemptTransfer {
            NSLog("[OsiriXBackupController] Não foi possível preparar o estudo %@ para envio.", studyUID)
        }

        return transferSuccess
        #else
        var study: DicomStudy?
        let fetchBlock = {
            guard let database = DicomDatabase.activeLocalDatabase(),
                  let studies = database.objects(forEntity: "Study") as? [DicomStudy] else {
                NSLog("[OsiriXBackupController] Não foi possível localizar o banco de dados ativo para o estudo %@.", studyUID)
                return
            }

            study = studies.first(where: { $0.objectID == studyID })
        }

        if Thread.isMainThread {
            fetchBlock()
        } else {
            DispatchQueue.main.sync(execute: fetchBlock)
        }

        guard let resolvedStudy = study else {
            NSLog("[OsiriXBackupController] Não foi possível localizar o estudo %@ para envio.", studyUID)
            return false
        }

        let outcome = transferPipeline.performTransfer(
            study: resolvedStudy,
            studyUID: studyUID,
            destination: destination,
            verification: verificationMode
        )

        return outcome.success
        #endif
    }

    /// Resolve the findscu executable path and update the stored backup settings.
    /// 
    /// Updates the controller's settings with the resolved path.
    /// - Returns: The resolved filesystem path to `findscu`, or `nil` if no executable was found.
    private func resolveFindscuPath() -> String? {
        let path = findscuLocator.resolve()
        updateSettings { $0.findscuPath = path }
        return path
    }

    /// Creates a `RemoteStudyChecker` configured for the given backup settings.
    /// 
    /// The checker is initialized with the destination host/port and AE titles from `settings`. Its `findscuResolver` returns a path captured before the checker is created. Its `failureAlertHandler` presents a findscu execution failure alert on the main thread using the controller's settings manager.
    /// - Parameter settings: Backup settings providing host, port, AE title, AE destination, and an optional `findscuPath`.
    /// - Returns: A `RemoteStudyChecker` instance configured for the provided settings.
    private func makeRemoteStudyChecker(settings: BackupSettings) -> RemoteStudyChecker {
        let resolvedFindscu = settings.findscuPath ?? resolveFindscuPath()
        RemoteStudyChecker(
            hostAddress: settings.hostAddress,
            portNumber: settings.portNumber,
            aeTitle: settings.aeTitle,
            aeDestination: settings.aeDestination,
            findscuResolver: { resolvedFindscu },
            failureAlertHandler: { [weak self] status, reason, output in
                DispatchQueue.main.async {
                    self?.settingsManager.presentFindscuExecutionFailureAlert(
                        status: status,
                        reason: reason,
                        output: output
                    )
                }
            }
        )
    }

    /// Applies a mutation to the current `BackupState` and returns the closure's result.
    /// - Parameter block: A closure that receives the current `BackupState` as an `inout` parameter to read or modify it.
    /// - Returns: The value returned by `block`.
    @discardableResult
    private func updateState<T>(_ block: (inout BackupState) -> T) -> T {
        backupStateManager.update(block)
    }

    /// Invoke a closure with the current backup state and return its result.
    /// 
    /// The read is performed through `backupStateManager`, providing a thread-safe snapshot of `BackupState` to the closure.
    /// - Parameter block: A closure that receives the current `BackupState` and returns a value.
    /// - Returns: The value produced by `block` when applied to the current `BackupState`.
    private func readState<T>(_ block: (BackupState) -> T) -> T {
        backupStateManager.read(block)
    }

    /// Reports whether a backup run is currently active.
    /// - Returns: `true` if a backup run is active, `false` otherwise.
    private func isBackupRunning() -> Bool {
        readState { $0.isBackupRunning }
    }

    /// Returns a thread-safe snapshot of the current backup settings.
    /// - Returns: The `BackupSettings` instance representing the current stored settings.
    private func readSettings() -> BackupSettings {
        settingsQueue.sync { settings }
    }

    /// Performs a thread-safe mutation of the controller's stored `BackupSettings` using the provided closure.
    /// - Parameters:
    ///   - block: A closure that receives the current `BackupSettings` as an `inout` parameter and applies desired mutations. The mutation is applied to the controller's stored settings before this method returns.
    private func updateSettings(_ block: (inout BackupSettings) -> Void) {
        settingsQueue.sync {
            block(&settings)
        }
    }

    /// Stores a snapshot of backup settings used for in-flight transfers, updating it atomically on the settings queue.
    /// - Parameter settings: The snapshot to use for the active backup; pass `nil` to clear the snapshot.
    private func setActiveBackupSettings(_ settings: BackupSettings?) {
        settingsQueue.sync {
            activeBackupSettings = settings
        }
    }

    /// Returns the snapshot of backup settings that should be used for in-flight transfers.
    /// - Returns: The active backup settings snapshot if one exists, otherwise the current persisted settings.
    private func activeSettingsSnapshot() -> BackupSettings {
        settingsQueue.sync {
            activeBackupSettings ?? settings
        }
    }
}
