import Foundation
import Cocoa

/// Represents different types of transfer errors with detailed information
public enum TransferErrorType {
    case configuration(ConfigurationValidationError)
    case connection(String)
    case studyTransfer(StudyTransferError)
    case verification(String)
    case dcmtkNotFound(String)
    case timeout(String)
    case insufficientSpace(String)
    case permissionDenied(String)
    case unknown(String)

    public var title: String {
        switch self {
        case .configuration:
            return "Erro de Configuração"
        case .connection:
            return "Erro de Conexão"
        case .studyTransfer:
            return "Erro na Transferência"
        case .verification:
            return "Erro na Verificação"
        case .dcmtkNotFound:
            return "Ferramenta DCMTK Não Encontrada"
        case .timeout:
            return "Tempo Esgotado"
        case .insufficientSpace:
            return "Espaço Insuficiente"
        case .permissionDenied:
            return "Permissão Negada"
        case .unknown:
            return "Erro Desconhecido"
        }
    }

    public var message: String {
        switch self {
        case .configuration(let error):
            return error.localizedDescription
        case .connection(let details):
            return "Não foi possível conectar ao servidor DICOM: \(details)"
        case .studyTransfer(let error):
            return error.localizedDescription
        case .verification(let details):
            return "Falha ao verificar o estudo no destino: \(details)"
        case .dcmtkNotFound(let tool):
            return "A ferramenta '\(tool)' do DCMTK não foi encontrada no sistema."
        case .timeout(let details):
            return "A operação excedeu o tempo limite: \(details)"
        case .insufficientSpace(let details):
            return "Espaço em disco insuficiente: \(details)"
        case .permissionDenied(let details):
            return "Permissão negada: \(details)"
        case .unknown(let details):
            return "Ocorreu um erro inesperado: \(details)"
        }
    }

    public var recoverySuggestion: String {
        switch self {
        case .configuration(let error):
            return error.recoverySuggestion ?? "Verifique as configurações e tente novamente."
        case .connection:
            return """
            • Verifique se o servidor DICOM está em execução
            • Confirme o endereço IP e porta estão corretos
            • Verifique se há firewalls bloqueando a conexão
            • Teste a conectividade usando ping ou telnet
            """
        case .studyTransfer(let error):
            return error.recoverySuggestion ?? "Verifique a conectividade e tente novamente."
        case .verification:
            return "Verifique se o servidor DICOM suporta consultas C-FIND."
        case .dcmtkNotFound(let tool):
            return """
            Instale o DCMTK usando um dos seguintes métodos:
            • Homebrew: brew install dcmtk
            • MacPorts: sudo port install dcmtk
            • Download: https://dicom.offis.de/dcmtk

            Após a instalação, '\(tool)' deve estar disponível em:
            • /opt/homebrew/bin/\(tool)
            • /usr/local/bin/\(tool)
            """
        case .timeout:
            return """
            • Verifique a velocidade da conexão de rede
            • Considere aumentar o timeout nas configurações
            • Tente transferir estudos menores primeiro
            """
        case .insufficientSpace:
            return "Libere espaço em disco e tente novamente."
        case .permissionDenied:
            return """
            • Verifique as permissões dos diretórios
            • Execute o OsiriX com privilégios adequados
            • Verifique as permissões do servidor DICOM
            """
        case .unknown:
            return "Consulte os logs para mais detalhes. Se o problema persistir, contate o suporte."
        }
    }

    public var alertStyle: NSAlert.Style {
        switch self {
        case .configuration, .dcmtkNotFound:
            return .warning
        case .insufficientSpace, .permissionDenied:
            return .critical
        default:
            return .informational
        }
    }
}

/// Handles and presents transfer errors to the user
public final class TransferErrorHandler {

    /// Presents an error to the user in a dialog
    /// - Parameters:
    ///   - errorType: The type of error that occurred
    ///   - studyUID: Optional study UID for context
    public static func presentError(_ errorType: TransferErrorType, studyUID: String? = nil) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = errorType.title

            var message = errorType.message
            if let studyUID {
                message = "Estudo: \(studyUID)\n\n\(message)"
            }

            alert.informativeText = message
            alert.alertStyle = errorType.alertStyle

            // Add recovery suggestion as additional info
            let suggestion = errorType.recoverySuggestion
            if !suggestion.isEmpty {
                alert.informativeText += "\n\n💡 Sugestões:\n\(suggestion)"
            }

            alert.addButton(withTitle: "OK")

            // Show details button for some errors
            if shouldShowDetails(for: errorType) {
                alert.addButton(withTitle: "Ver Detalhes")
            }

            let response = alert.runModal()

            if response == .alertSecondButtonReturn {
                showDetailedErrorLog(errorType, studyUID: studyUID)
            }
        }
    }

    /// Logs an error without showing UI
    /// - Parameters:
    ///   - errorType: The type of error
    ///   - studyUID: Optional study UID
    public static func logError(_ errorType: TransferErrorType, studyUID: String? = nil) {
        let studyInfo = studyUID.map { " [Study: \($0)]" } ?? ""
        NSLog("[TransferError]\(studyInfo) %@ - %@", errorType.logTitle, errorType.logMessage)
    }

    /// Creates a user-friendly error message from a generic Error
    /// - Parameter error: The error to convert
    /// - Returns: TransferErrorType
    public static func classify(_ error: Error) -> TransferErrorType {
        // Check for known error types
        if let studyError = error as? StudyTransferError {
            return .studyTransfer(studyError)
        }

        if let configError = error as? ConfigurationValidationError {
            return .configuration(configError)
        }

        if let findscuError = error as? FindscuProcessError {
            return .verification(findscuError.localizedDescription)
        }

        if let storescuError = error as? StorescuProcessError {
            return .studyTransfer(.storescuExecutionFailed(storescuError.localizedDescription))
        }

        // Check for common error patterns in description
        let errorDescription = error.localizedDescription.lowercased()

        if errorDescription.contains("connection") || errorDescription.contains("network") {
            return .connection(error.localizedDescription)
        }

        if errorDescription.contains("timeout") || errorDescription.contains("timed out") {
            return .timeout(error.localizedDescription)
        }

        if errorDescription.contains("space") || errorDescription.contains("disk full") {
            return .insufficientSpace(error.localizedDescription)
        }

        if errorDescription.contains("permission") || errorDescription.contains("access denied") {
            return .permissionDenied(error.localizedDescription)
        }

        if errorDescription.contains("not found") {
            return .dcmtkNotFound(error.localizedDescription)
        }

        // Default to unknown
        return .unknown(error.localizedDescription)
    }

    // MARK: - Private Helpers

    private static func shouldShowDetails(for errorType: TransferErrorType) -> Bool {
        switch errorType {
        case .unknown, .studyTransfer, .connection, .verification:
            return true
        default:
            return false
        }
    }

    private static func showDetailedErrorLog(_ errorType: TransferErrorType, studyUID: String?) {
        let alert = NSAlert()
        alert.messageText = "Detalhes do Erro"

        var details = """
        Tipo: \(errorType.title)
        Mensagem: \(errorType.message)
        """

        if let studyUID {
            details += "\nEstudo: \(studyUID)"
        }

        details += "\n\nSugestões de Recuperação:\n\(errorType.recoverySuggestion)"

        // Add timestamp
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        details += "\n\nTimestamp: \(formatter.string(from: Date()))"

        alert.informativeText = details
        alert.addButton(withTitle: "Fechar")
        alert.addButton(withTitle: "Copiar para Área de Transferência")

        let response = alert.runModal()

        if response == .alertSecondButtonReturn {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(details, forType: .string)
        }
    }
}

private extension TransferErrorType {
    var logTitle: String {
        switch self {
        case .configuration:
            return "Configuration Error"
        case .connection:
            return "Connection Error"
        case .studyTransfer:
            return "Transfer Error"
        case .verification:
            return "Verification Error"
        case .dcmtkNotFound:
            return "DCMTK Tool Not Found"
        case .timeout:
            return "Timeout"
        case .insufficientSpace:
            return "Insufficient Space"
        case .permissionDenied:
            return "Permission Denied"
        case .unknown:
            return "Unknown Error"
        }
    }

    var logMessage: String {
        switch self {
        case .configuration(let error):
            return "Configuration validation failed: \(error.localizedDescription)"
        case .connection(let details):
            return "Could not connect to the DICOM server: \(details)"
        case .studyTransfer(let error):
            return "Study transfer failed: \(error.localizedDescription)"
        case .verification(let details):
            return "Failed to verify the study at the destination: \(details)"
        case .dcmtkNotFound(let tool):
            return "DCMTK tool '\(tool)' was not found on the system."
        case .timeout(let details):
            return "The operation timed out: \(details)"
        case .insufficientSpace(let details):
            return "Insufficient disk space: \(details)"
        case .permissionDenied(let details):
            return "Permission denied: \(details)"
        case .unknown(let details):
            return "Unexpected error: \(details)"
        }
    }
}

/// Extension to capture and handle errors in transfer operations
public extension OsiriXTransferQueueItem {
    /// Sets error information from a TransferErrorType
    func setError(_ errorType: TransferErrorType) {
        self.lastError = errorType.message
        self.status = .failed

        // Log the error
        TransferErrorHandler.logError(errorType, studyUID: self.studyUID)
    }

    /// Sets error information from a generic Error
    func setError(_ error: Error) {
        let errorType = TransferErrorHandler.classify(error)
        setError(errorType)
    }
}
