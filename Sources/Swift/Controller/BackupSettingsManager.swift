import Cocoa

struct BackupSettings {
    var hostAddress = "127.0.0.1"
    var portNumber = 104
    var aeDestination = "DESTINO"
    var aeTitle = "OSIRIX"
    var skipVerification = false
    var useSimpleVerification = true
    var findscuPath: String?
    var storescuPath: String?
}

struct BackupSettingsUIBindings {
    let hostField: NSTextField?
    let portField: NSTextField?
    let aeDestinationField: NSTextField?
    let aeTitleField: NSTextField?
    let skipVerificationCheckbox: NSButton?
    let simpleVerificationCheckbox: NSButton?
}

final class BackupSettingsManager {
    private enum Keys {
        static let hostAddress = "OsiriXBackupHostAddress"
        static let portNumber = "OsiriXBackupPortNumber"
        static let aeDestination = "OsiriXBackupAEDestination"
        static let aeTitle = "OsiriXBackupAETitle"
        static let findscuPath = "OsiriXBackupFindscuPath"
        static let storescuPath = "OsiriXBackupStorescuPath"
        static let skipVerification = "OsiriXBackupSkipVerification"
        static let useSimpleVerification = "OsiriXBackupUseSimpleVerification"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Loads backup configuration from `UserDefaults`, applying struct defaults when stored values are absent or invalid.
    /// 
    /// The returned settings use stored string values for host address and AE fields when present; the port number from
    /// `UserDefaults` is used only if it is nonzero (otherwise the `BackupSettings` default is preserved). Optional paths
    /// for `findscu` and `storescu` are loaded as optional strings. `skipVerification` is read as a boolean (defaults to
    /// `false` if missing). If the `useSimpleVerification` key is absent, this method forces `true`; otherwise it uses the
    /// stored boolean value.
    /// - Returns: A `BackupSettings` instance populated from `UserDefaults` with sensible defaults applied.
    func loadSettings() -> BackupSettings {
        var settings = BackupSettings()
        settings.hostAddress = defaults.string(forKey: Keys.hostAddress) ?? settings.hostAddress

        let portNumber = defaults.integer(forKey: Keys.portNumber)
        settings.portNumber = portNumber == 0 ? settings.portNumber : portNumber

        settings.aeDestination = defaults.string(forKey: Keys.aeDestination) ?? settings.aeDestination
        settings.aeTitle = defaults.string(forKey: Keys.aeTitle) ?? settings.aeTitle
        settings.findscuPath = defaults.string(forKey: Keys.findscuPath)
        settings.storescuPath = defaults.string(forKey: Keys.storescuPath)
        settings.skipVerification = defaults.bool(forKey: Keys.skipVerification)

        settings.useSimpleVerification = (defaults.object(forKey: Keys.useSimpleVerification) as? Bool) ?? true

        return settings
    }

    /// Update the provided UI bindings to reflect the values in `settings`.
    /// Ensures the updates run on the main thread; if called off the main thread the updates are performed synchronously on the main queue.
    /// - Parameters:
    ///   - settings: BackupSettings whose `hostAddress`, `portNumber`, `aeDestination`, `aeTitle`, `skipVerification`, and `useSimpleVerification` are applied to the UI.
    ///   - bindings: BackupSettingsUIBindings containing optional text fields and checkboxes; any `nil` control is ignored.
    func apply(_ settings: BackupSettings, to bindings: BackupSettingsUIBindings) {
        let applyBlock = {
            bindings.hostField?.stringValue = settings.hostAddress
            bindings.portField?.stringValue = "\(settings.portNumber)"
            bindings.aeDestinationField?.stringValue = settings.aeDestination
            bindings.aeTitleField?.stringValue = settings.aeTitle
            bindings.skipVerificationCheckbox?.state = settings.skipVerification ? .on : .off
            bindings.simpleVerificationCheckbox?.state = settings.useSimpleVerification ? .on : .off
        }

        if Thread.isMainThread {
            applyBlock()
        } else {
            DispatchQueue.main.sync(execute: applyBlock)
        }
    }

    /// Builds a `BackupSettings` by reading values from the provided UI bindings and falling back to the supplied defaults.
    /// - Parameters:
    ///   - bindings: UI text fields and checkbox bindings to read values from; missing controls are ignored.
    ///   - fallback: Base settings used when a UI value is absent or empty.
    /// - Returns: A `BackupSettings` populated with values read from the UI. Text fields are trimmed; `portNumber` keeps the fallback value when parsing fails or the field is missing; `skipVerification` is `true` when its checkbox state is `.on`; `useSimpleVerification` is `true` unless its checkbox state is explicitly `.off`.
    func captureSettingsFromUI(_ bindings: BackupSettingsUIBindings, fallback: BackupSettings) -> BackupSettings {
        var settings = fallback
        settings.hostAddress = bindings.hostField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? settings.hostAddress
        let portValue = bindings.portField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.portNumber = portValue.flatMap(Int.init) ?? settings.portNumber
        settings.aeDestination = bindings.aeDestinationField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? settings.aeDestination
        settings.aeTitle = bindings.aeTitleField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? settings.aeTitle
        settings.skipVerification = bindings.skipVerificationCheckbox?.state == .on
        settings.useSimpleVerification = bindings.simpleVerificationCheckbox?.state != .off
        return settings
    }

    /// Persist the given backup settings into the configured `UserDefaults`.
    /// - Parameter settings: The `BackupSettings` whose values will be saved. The method stores `hostAddress`, `portNumber`, `aeDestination`, `aeTitle`, `skipVerification`, and `useSimpleVerification`; it also updates the optional `findscuPath` and `storescuPath` keys, setting or removing them as appropriate.
    func persistSettings(_ settings: BackupSettings) {
        defaults.set(settings.hostAddress, forKey: Keys.hostAddress)
        defaults.set(settings.portNumber, forKey: Keys.portNumber)
        defaults.set(settings.aeDestination, forKey: Keys.aeDestination)
        defaults.set(settings.aeTitle, forKey: Keys.aeTitle)
        updateOptionalString(settings.findscuPath, forKey: Keys.findscuPath)
        updateOptionalString(settings.storescuPath, forKey: Keys.storescuPath)
        defaults.set(settings.skipVerification, forKey: Keys.skipVerification)
        defaults.set(settings.useSimpleVerification, forKey: Keys.useSimpleVerification)
    }

    /// Persist the filesystem path for the `findscu` tool, or remove it when `nil`.
    /// - Parameter path: The new path to store for `findscu`, or `nil` to remove the stored value.
    func updateFindscuPath(_ path: String?) {
        updateOptionalString(path, forKey: Keys.findscuPath)
    }

    /// Updates the stored path for the `storescu` tool in UserDefaults.
    /// - Parameter path: The filesystem path to store for `storescu`; pass `nil` to remove the stored value.
    func updateStorescuPath(_ path: String?) {
        updateOptionalString(path, forKey: Keys.storescuPath)
    }

    /// Validates DICOM connection parameters derived from the provided backup settings.
    /// - Parameter settings: BackupSettings whose host, port, calling AE (aeTitle) and called AE (aeDestination) are used for validation.
    /// - Returns: A ValidationResult indicating whether the constructed DICOM configuration is valid and, if not, containing an error message and any recovery suggestions.
    func validationResult(for settings: BackupSettings) -> ValidationResult {
        let config = DicomConfiguration(
            host: settings.hostAddress,
            port: settings.portNumber,
            callingAE: settings.aeTitle,
            calledAE: settings.aeDestination
        )

        return ConfigurationValidator.validate(config)
    }

    /// Validates backup DICOM configuration and presents a modal alert describing problems when validation fails.
    /// 
    /// When validation fails, displays an `NSAlert` with the message "Configuração Inválida", the validator's error message,
    /// and, if present, recovery suggestions under "Sugestões:".
    /// - Returns: `true` if the settings are valid, `false` otherwise.
    func validateConfiguration(_ settings: BackupSettings) -> Bool {
        let result = validationResult(for: settings)
        guard !result.isValid else { return true }

        let alert = NSAlert()
        alert.messageText = "Configuração Inválida"
        alert.informativeText = result.errorMessage

        if !result.recoverySuggestions.isEmpty {
            alert.informativeText += "\n\nSugestões:\n" + result.recoverySuggestions
        }

        alert.addButton(withTitle: "OK")
        alert.alertStyle = .warning
        alert.runModal()
        return false
    }

    /// Displays an alert informing the user that the `findscu` tool is missing.
    /// 
    /// The alert explains that `findscu` is required to verify the existence of studies at the destination, suggests adjusting settings or enabling "Skip verification", includes an "OK" button, and is run modally.
    func presentFindscuMissingAlert() {
        let alert = NSAlert()
        alert.messageText = "Ferramenta findscu não encontrada"
        alert.informativeText = "O utilitário findscu é necessário para verificar a existência de estudos no destino. Ajuste as configurações ou habilite 'Pular verificação'."
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    /// Displays a modal alert describing a failed run of the `findscu` tool.
    /// - Parameters:
    ///   - status: The process exit status code returned by `findscu`.
    ///   - reason: The `Process.TerminationReason` indicating how the process terminated (e.g., exit or uncaught signal).
    ///   - output: Captured standard output and standard error from `findscu`; if non-empty it is appended to the alert message.
    func presentFindscuExecutionFailureAlert(status: Int32, reason: Process.TerminationReason, output: String) {
        let alert = NSAlert()
        alert.messageText = "Falha ao executar findscu"

        let reasonDescription: String
        switch reason {
        case .exit:
            reasonDescription = "exit"
        case .uncaughtSignal:
            reasonDescription = "signal"
        @unknown default:
            reasonDescription = "unknown"
        }

        var informativeText = "findscu terminou com código \(status) (motivo: \(reasonDescription))."
        if !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            informativeText += "\n\nSaída:\n\(output)"
        }

        alert.informativeText = informativeText
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    /// Stores the given string in UserDefaults for `key`, or removes the key if `value` is `nil`.
    /// - Parameters:
    ///   - value: The string to store; when `nil`, the value for `key` is removed from UserDefaults.
    ///   - key: The UserDefaults key to set or remove.
    private func updateOptionalString(_ value: String?, forKey key: String) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
