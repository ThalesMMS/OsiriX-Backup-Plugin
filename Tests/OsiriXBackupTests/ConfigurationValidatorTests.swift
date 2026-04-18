import XCTest
@testable import OsiriXBackupPlugin

final class ConfigurationValidatorTests: XCTestCase {

    // MARK: - Host Validation Tests

    func testValidIPv4Addresses() {
        XCTAssertNil(ConfigurationValidator.validateHost("192.168.1.1"))
        XCTAssertNil(ConfigurationValidator.validateHost("10.0.0.1"))
        XCTAssertNil(ConfigurationValidator.validateHost("172.16.0.1"))
        XCTAssertNil(ConfigurationValidator.validateHost("127.0.0.1"))
        XCTAssertNil(ConfigurationValidator.validateHost("0.0.0.0"))
        XCTAssertNil(ConfigurationValidator.validateHost("255.255.255.255"))
    }

    func testInvalidIPv4Addresses() {
        XCTAssertNotNil(ConfigurationValidator.validateHost("256.1.1.1"))
        XCTAssertNotNil(ConfigurationValidator.validateHost("192.168.1"))
        XCTAssertNotNil(ConfigurationValidator.validateHost("192.168.1.1.1"))
        XCTAssertNotNil(ConfigurationValidator.validateHost("192.168.-1.1"))
        XCTAssertNotNil(ConfigurationValidator.validateHost("192.168.01.1")) // Leading zero
    }

    func testValidIPv6Addresses() {
        XCTAssertNil(ConfigurationValidator.validateHost("2001:0db8:85a3:0000:0000:8a2e:0370:7334"))
        XCTAssertNil(ConfigurationValidator.validateHost("2001:db8:85a3::8a2e:370:7334")) // Compressed
        XCTAssertNil(ConfigurationValidator.validateHost("::1")) // Loopback
        XCTAssertNil(ConfigurationValidator.validateHost("fe80::1"))
        XCTAssertNil(ConfigurationValidator.validateHost("::"))
        XCTAssertNil(ConfigurationValidator.validateHost("::ffff:192.168.1.10"))
    }

    func testInvalidIPv6Addresses() {
        XCTAssertNotNil(ConfigurationValidator.validateHost("2001:0db8:85a3::8a2e::7334")) // Double ::
        XCTAssertNotNil(ConfigurationValidator.validateHost("gggg::1")) // Invalid hex
        XCTAssertNotNil(ConfigurationValidator.validateHost("2001:db8:85a3:0:0:8a2e:370:7334:extra")) // Too many parts
    }

    func testMalformedIPv6IsClassifiedAsIPAddressError() {
        let error = ConfigurationValidator.validateHost("2001:db8:::1")

        if case .invalidIPAddress = error {
            // Expected
        } else {
            XCTFail("Expected invalidIPAddress for malformed IPv6 host")
        }
    }

    func testValidHostnames() {
        XCTAssertNil(ConfigurationValidator.validateHost("localhost"))
        XCTAssertNil(ConfigurationValidator.validateHost("example.com"))
        XCTAssertNil(ConfigurationValidator.validateHost("sub.domain.example.com"))
        XCTAssertNil(ConfigurationValidator.validateHost("my-server"))
        XCTAssertNil(ConfigurationValidator.validateHost("server01"))
        XCTAssertNil(ConfigurationValidator.validateHost("pacs-server.hospital.local"))
        XCTAssertNil(ConfigurationValidator.validateHost("pacs-server.hospital.local."))
    }

    func testInvalidHostnames() {
        XCTAssertNotNil(ConfigurationValidator.validateHost("-invalid"))
        XCTAssertNotNil(ConfigurationValidator.validateHost("invalid-"))
        XCTAssertNotNil(ConfigurationValidator.validateHost("invalid..com"))
        XCTAssertNotNil(ConfigurationValidator.validateHost("invalid_.com"))

        // Very long hostname (>253 characters)
        let longHostname = String(repeating: "a", count: 254) + ".com"
        XCTAssertNotNil(ConfigurationValidator.validateHost(longHostname))

        // Label too long (>63 characters)
        let longLabel = String(repeating: "a", count: 64) + ".com"
        XCTAssertNotNil(ConfigurationValidator.validateHost(longLabel))
    }

    func testEmptyHost() {
        let error = ConfigurationValidator.validateHost("")
        XCTAssertNotNil(error)
        if case .emptyHost = error! {
            // Expected
        } else {
            XCTFail("Expected emptyHost error")
        }
    }

    func testHostWithWhitespace() {
        XCTAssertNil(ConfigurationValidator.validateHost("  192.168.1.1  ")) // Should trim
        XCTAssertNil(ConfigurationValidator.validateHost("\tlocalhost\n")) // Should trim
    }

    // MARK: - Port Validation Tests

    func testValidPorts() {
        XCTAssertNil(ConfigurationValidator.validatePort(1))
        XCTAssertNil(ConfigurationValidator.validatePort(80))
        XCTAssertNil(ConfigurationValidator.validatePort(104))
        XCTAssertNil(ConfigurationValidator.validatePort(11112))
        XCTAssertNil(ConfigurationValidator.validatePort(65535))
    }

    func testInvalidPorts() {
        XCTAssertNotNil(ConfigurationValidator.validatePort(0))
        XCTAssertNotNil(ConfigurationValidator.validatePort(-1))
        XCTAssertNotNil(ConfigurationValidator.validatePort(65536))
        XCTAssertNotNil(ConfigurationValidator.validatePort(100000))
        XCTAssertNotNil(ConfigurationValidator.validatePort(-100))
    }

    // MARK: - AE Title Validation Tests

    func testValidAETitles() {
        XCTAssertNil(ConfigurationValidator.validateAETitle("OSIRIX"))
        XCTAssertNil(ConfigurationValidator.validateAETitle("PACS-SERVER"))
        XCTAssertNil(ConfigurationValidator.validateAETitle("SERVER_01"))
        XCTAssertNil(ConfigurationValidator.validateAETitle("A"))
        XCTAssertNil(ConfigurationValidator.validateAETitle("1234567890123456")) // Max 16 chars
        XCTAssertNil(ConfigurationValidator.validateAETitle("MY-AE_TITLE"))
    }

    func testInvalidAETitles() {
        // Too long
        let tooLong = String(repeating: "A", count: 17)
        if case .aeTitleTooLong = ConfigurationValidator.validateAETitle(tooLong)! {
            // Expected
        } else {
            XCTFail("Expected aeTitleTooLong error")
        }

        // Empty
        if case .emptyAETitle = ConfigurationValidator.validateAETitle("")! {
            // Expected
        } else {
            XCTFail("Expected emptyAETitle error")
        }

        // Invalid characters
        XCTAssertNotNil(ConfigurationValidator.validateAETitle("INVALID SPACE"))
        XCTAssertNotNil(ConfigurationValidator.validateAETitle("INVALID@CHAR"))
        XCTAssertNotNil(ConfigurationValidator.validateAETitle("INVALID.DOT"))
        XCTAssertNotNil(ConfigurationValidator.validateAETitle("INVALID/SLASH"))
    }

    func testAETitleWithWhitespace() {
        // Should trim whitespace
        XCTAssertNil(ConfigurationValidator.validateAETitle("  OSIRIX  "))
        XCTAssertNil(ConfigurationValidator.validateAETitle("\tSERVER\n"))
    }

    func testAETitleCaseInsensitivity() {
        // Lowercase should be valid (will be converted to uppercase in validation)
        XCTAssertNil(ConfigurationValidator.validateAETitle("osirix"))
        XCTAssertNil(ConfigurationValidator.validateAETitle("PaCs-SeRvEr"))
    }

    // MARK: - Destination AE Validation Tests

    func testValidDestinationAE() {
        XCTAssertNil(ConfigurationValidator.validateDestinationAE("DESTINATION"))
        XCTAssertNil(ConfigurationValidator.validateDestinationAE("DEST-SERVER"))
        XCTAssertNil(ConfigurationValidator.validateDestinationAE("PACS_01"))
    }

    func testInvalidDestinationAE() {
        // Too long
        let tooLong = String(repeating: "A", count: 17)
        if case .destinationAETooLong = ConfigurationValidator.validateDestinationAE(tooLong)! {
            // Expected
        } else {
            XCTFail("Expected destinationAETooLong error")
        }

        // Empty
        if case .emptyDestinationAE = ConfigurationValidator.validateDestinationAE("")! {
            // Expected
        } else {
            XCTFail("Expected emptyDestinationAE error")
        }

        // Invalid characters
        XCTAssertNotNil(ConfigurationValidator.validateDestinationAE("INVALID SPACE"))
        XCTAssertNotNil(ConfigurationValidator.validateDestinationAE("INVALID@CHAR"))
    }

    // MARK: - Complete Configuration Validation Tests

    func testValidCompleteConfiguration() {
        let config = DicomConfiguration(
            host: "192.168.1.100",
            port: 104,
            callingAE: "OSIRIX",
            calledAE: "PACS-SERVER"
        )

        let result = ConfigurationValidator.validate(config)
        XCTAssertTrue(result.isValid)
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertTrue(result.errorMessage.isEmpty)
    }

    func testInvalidCompleteConfiguration() {
        let config = DicomConfiguration(
            host: "",
            port: 0,
            callingAE: "",
            calledAE: ""
        )

        let result = ConfigurationValidator.validate(config)
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.errors.count, 4) // All fields invalid
        XCTAssertFalse(result.errorMessage.isEmpty)
    }

    func testPartiallyInvalidConfiguration() {
        let config = DicomConfiguration(
            host: "192.168.1.100",
            port: 70000, // Invalid
            callingAE: "OSIRIX",
            calledAE: "" // Invalid
        )

        let result = ConfigurationValidator.validate(config)
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.errors.count, 2)
    }

    func testConfigurationWithHostname() {
        let config = DicomConfiguration(
            host: "pacs.hospital.local",
            port: 11112,
            callingAE: "OSIRIX-BACKUP",
            calledAE: "MAIN-PACS"
        )

        let result = ConfigurationValidator.validate(config)
        XCTAssertTrue(result.isValid)
    }

    func testConfigurationWithIPv6() {
        let config = DicomConfiguration(
            host: "::1",
            port: 104,
            callingAE: "LOCAL",
            calledAE: "REMOTE"
        )

        let result = ConfigurationValidator.validate(config)
        XCTAssertTrue(result.isValid)
    }

    // MARK: - Error Messages Tests

    func testErrorMessagesAreDescriptive() {
        let error = ConfigurationValidator.validatePort(70000)
        XCTAssertNotNil(error?.errorDescription)
        XCTAssertTrue(error!.errorDescription!.contains("70000"))

        let hostError = ConfigurationValidator.validateHost("999.999.999.999")
        XCTAssertNotNil(hostError?.errorDescription)

        let aeError = ConfigurationValidator.validateAETitle("")
        XCTAssertNotNil(aeError?.errorDescription)
    }

    func testRecoverySuggestions() {
        let portError = ConfigurationValidator.validatePort(0)
        XCTAssertNotNil(portError?.recoverySuggestion)
        XCTAssertTrue(portError!.recoverySuggestion!.contains("104"))

        let aeError = ConfigurationValidator.validateAETitle("INVALID@CHAR")
        XCTAssertNotNil(aeError?.recoverySuggestion)
    }

    // MARK: - Edge Cases

    func testWhitespaceOnlyValues() {
        XCTAssertNotNil(ConfigurationValidator.validateHost("   "))
        XCTAssertNotNil(ConfigurationValidator.validateAETitle("   "))
        XCTAssertNotNil(ConfigurationValidator.validateDestinationAE("\t\n"))
    }

    func testBoundaryValues() {
        // Port boundaries
        XCTAssertNil(ConfigurationValidator.validatePort(1)) // Min valid
        XCTAssertNil(ConfigurationValidator.validatePort(65535)) // Max valid
        XCTAssertNotNil(ConfigurationValidator.validatePort(0)) // Below min
        XCTAssertNotNil(ConfigurationValidator.validatePort(65536)) // Above max

        // AE Title length boundaries
        XCTAssertNil(ConfigurationValidator.validateAETitle(String(repeating: "A", count: 16))) // Max valid
        XCTAssertNotNil(ConfigurationValidator.validateAETitle(String(repeating: "A", count: 17))) // Too long
    }

    func testSpecialCharactersInHost() {
        XCTAssertNil(ConfigurationValidator.validateHost("my-server.example.com"))
        XCTAssertNil(ConfigurationValidator.validateHost("server-01.local"))
        XCTAssertNotNil(ConfigurationValidator.validateHost("server_01.com")) // Underscore not allowed in hostname
    }

    func testCommonDICOMPorts() {
        XCTAssertNil(ConfigurationValidator.validatePort(104)) // Standard DICOM
        XCTAssertNil(ConfigurationValidator.validatePort(11112)) // Common alternative
        XCTAssertNil(ConfigurationValidator.validatePort(4006)) // Another common port
    }
}
