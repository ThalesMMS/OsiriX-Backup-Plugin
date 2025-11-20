import Foundation

/// Errors that can occur during configuration validation
public enum ConfigurationValidationError: LocalizedError {
    case emptyHost
    case invalidIPAddress(String)
    case invalidHostname(String)
    case invalidPort(Int)
    case emptyAETitle
    case invalidAETitleFormat(String)
    case aeTitleTooLong(String, length: Int)
    case emptyDestinationAE
    case invalidDestinationAEFormat(String)
    case destinationAETooLong(String, length: Int)

    public var errorDescription: String? {
        switch self {
        case .emptyHost:
            return "O endereço do host não pode estar vazio."
        case .invalidIPAddress(let ip):
            return "Endereço IP inválido: '\(ip)'. Use formato IPv4 (ex: 192.168.1.1) ou IPv6."
        case .invalidHostname(let host):
            return "Nome do host inválido: '\(host)'. Use um nome de domínio válido ou endereço IP."
        case .invalidPort(let port):
            return "Porta inválida: \(port). Use um valor entre 1 e 65535."
        case .emptyAETitle:
            return "O AE Title local não pode estar vazio."
        case .invalidAETitleFormat(let ae):
            return "AE Title inválido: '\(ae)'. Use apenas letras, números, hífens e underscores."
        case .aeTitleTooLong(let ae, let length):
            return "AE Title muito longo: '\(ae)' (\(length) caracteres). Máximo permitido: 16 caracteres."
        case .emptyDestinationAE:
            return "O AE Destination não pode estar vazio."
        case .invalidDestinationAEFormat(let ae):
            return "AE Destination inválido: '\(ae)'. Use apenas letras, números, hífens e underscores."
        case .destinationAETooLong(let ae, let length):
            return "AE Destination muito longo: '\(ae)' (\(length) caracteres). Máximo permitido: 16 caracteres."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .emptyHost:
            return "Preencha o campo 'Host' com um endereço IP ou nome de domínio válido."
        case .invalidIPAddress:
            return "Verifique se o endereço IP está no formato correto (ex: 192.168.1.100)."
        case .invalidHostname:
            return "Verifique se o nome do host está correto ou use um endereço IP."
        case .invalidPort:
            return "Use uma porta válida. Portas DICOM comuns: 104, 11112, 4006."
        case .emptyAETitle:
            return "Preencha o campo 'AE Title Local' com um identificador válido (ex: OSIRIX)."
        case .invalidAETitleFormat:
            return "Use apenas letras maiúsculas, números, hífens (-) e underscores (_)."
        case .aeTitleTooLong:
            return "Reduza o tamanho do AE Title para no máximo 16 caracteres."
        case .emptyDestinationAE:
            return "Preencha o campo 'AE Destination' com o identificador do servidor destino."
        case .invalidDestinationAEFormat:
            return "Use apenas letras maiúsculas, números, hífens (-) e underscores (_)."
        case .destinationAETooLong:
            return "Reduza o tamanho do AE Destination para no máximo 16 caracteres."
        }
    }
}

/// Validation result containing all validation errors
public struct ValidationResult {
    public let isValid: Bool
    public let errors: [ConfigurationValidationError]

    public var errorMessage: String {
        guard !errors.isEmpty else { return "" }
        return errors.map { $0.localizedDescription }.joined(separator: "\n")
    }

    public var recoverySuggestions: String {
        guard !errors.isEmpty else { return "" }
        return errors.compactMap { $0.recoverySuggestion }.joined(separator: "\n")
    }
}

/// Configuration data to be validated
public struct DicomConfiguration {
    public let host: String
    public let port: Int
    public let callingAE: String
    public let calledAE: String

    public init(host: String, port: Int, callingAE: String, calledAE: String) {
        self.host = host
        self.port = port
        self.callingAE = callingAE
        self.calledAE = calledAE
    }
}

/// Validates DICOM configuration settings
public final class ConfigurationValidator {

    /// Maximum length for DICOM AE titles as per DICOM standard
    private static let maxAETitleLength = 16

    /// Validates the complete DICOM configuration
    /// - Parameter config: The configuration to validate
    /// - Returns: ValidationResult containing validation status and any errors
    public static func validate(_ config: DicomConfiguration) -> ValidationResult {
        var errors: [ConfigurationValidationError] = []

        // Validate host
        if let hostError = validateHost(config.host) {
            errors.append(hostError)
        }

        // Validate port
        if let portError = validatePort(config.port) {
            errors.append(portError)
        }

        // Validate calling AE (local AE Title)
        if let aeError = validateAETitle(config.callingAE, fieldName: "AE Title") {
            errors.append(aeError)
        }

        // Validate called AE (destination AE)
        if let destError = validateDestinationAE(config.calledAE) {
            errors.append(destError)
        }

        return ValidationResult(isValid: errors.isEmpty, errors: errors)
    }

    /// Validates a host address (IP or hostname)
    /// - Parameter host: The host address to validate
    /// - Returns: ConfigurationValidationError if invalid, nil if valid
    public static func validateHost(_ host: String) -> ConfigurationValidationError? {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            return .emptyHost
        }

        // Check if it's a valid IPv4 address
        if isValidIPv4(trimmed) {
            return nil
        }

        // Check if it's a valid IPv6 address
        if isValidIPv6(trimmed) {
            return nil
        }

        // Check if it's a valid hostname
        if isValidHostname(trimmed) {
            return nil
        }

        // If none of the above, it's invalid
        if trimmed.contains(".") && !isValidIPv4(trimmed) {
            return .invalidIPAddress(trimmed)
        } else {
            return .invalidHostname(trimmed)
        }
    }

    /// Validates a port number
    /// - Parameter port: The port number to validate
    /// - Returns: ConfigurationValidationError if invalid, nil if valid
    public static func validatePort(_ port: Int) -> ConfigurationValidationError? {
        if port < 1 || port > 65535 {
            return .invalidPort(port)
        }
        return nil
    }

    /// Validates an AE Title (Application Entity Title)
    /// - Parameters:
    ///   - aeTitle: The AE Title to validate
    ///   - fieldName: Name of the field for error messages
    /// - Returns: ConfigurationValidationError if invalid, nil if valid
    public static func validateAETitle(_ aeTitle: String, fieldName: String = "AE Title") -> ConfigurationValidationError? {
        let trimmed = aeTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            return .emptyAETitle
        }

        // DICOM AE Titles must be <= 16 characters
        if trimmed.count > maxAETitleLength {
            return .aeTitleTooLong(trimmed, length: trimmed.count)
        }

        // DICOM AE Titles should only contain alphanumeric characters, hyphens, and underscores
        // and should not have leading/trailing spaces (already trimmed)
        let allowedCharacterSet = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        if trimmed.uppercased().rangeOfCharacter(from: allowedCharacterSet.inverted) != nil {
            return .invalidAETitleFormat(trimmed)
        }

        return nil
    }

    /// Validates a destination AE Title
    /// - Parameter destAE: The destination AE to validate
    /// - Returns: ConfigurationValidationError if invalid, nil if valid
    public static func validateDestinationAE(_ destAE: String) -> ConfigurationValidationError? {
        let trimmed = destAE.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            return .emptyDestinationAE
        }

        if trimmed.count > maxAETitleLength {
            return .destinationAETooLong(trimmed, length: trimmed.count)
        }

        let allowedCharacterSet = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        if trimmed.uppercased().rangeOfCharacter(from: allowedCharacterSet.inverted) != nil {
            return .invalidDestinationAEFormat(trimmed)
        }

        return nil
    }

    // MARK: - Private Validation Helpers

    private static func isValidIPv4(_ string: String) -> Bool {
        let parts = string.split(separator: ".")
        guard parts.count == 4 else { return false }

        return parts.allSatisfy { part in
            guard let num = Int(part), num >= 0, num <= 255 else { return false }
            // Ensure no leading zeros (except for "0" itself)
            return part == "0" || !part.hasPrefix("0")
        }
    }

    private static func isValidIPv6(_ string: String) -> Bool {
        // Basic IPv6 validation - accepts standard and compressed formats
        let parts = string.split(separator: ":")
        guard parts.count >= 3 && parts.count <= 8 else { return false }

        // Check for double colon (compression)
        let doubleColonCount = string.components(separatedBy: "::").count - 1
        guard doubleColonCount <= 1 else { return false }

        // Validate each part is valid hex (0-FFFF)
        let hexCharacterSet = CharacterSet(charactersIn: "0123456789ABCDEFabcdef")
        return parts.allSatisfy { part in
            if part.isEmpty { return true } // Empty parts are ok in compressed format
            guard part.count <= 4 else { return false }
            return part.rangeOfCharacter(from: hexCharacterSet.inverted) == nil
        }
    }

    private static func isValidHostname(_ string: String) -> Bool {
        // Hostname validation according to RFC 1123
        // - Can contain alphanumeric characters and hyphens
        // - Each label must be between 1 and 63 characters
        // - Total length must not exceed 253 characters
        // - Labels cannot start or end with hyphens

        guard !string.isEmpty && string.count <= 253 else { return false }

        let labels = string.split(separator: ".")
        guard !labels.isEmpty else { return false }

        let labelPattern = "^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$"
        guard let regex = try? NSRegularExpression(pattern: labelPattern) else { return false }

        return labels.allSatisfy { label in
            guard label.count >= 1 && label.count <= 63 else { return false }
            let range = NSRange(location: 0, length: label.utf16.count)
            return regex.firstMatch(in: String(label), range: range) != nil
        }
    }
}
