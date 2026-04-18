import XCTest
import AppKit

final class BackupSettingsManagerTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var manager: BackupSettingsManager!

    override func setUp() {
        super.setUp()
        suiteName = "BackupSettingsManagerTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
        manager = BackupSettingsManager(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        manager = nil
        suiteName = nil
        super.tearDown()
    }

    func testValidationReportsAllMissingRequiredFields() {
        let settings = BackupSettings(
            hostAddress: "",
            portNumber: 0,
            aeDestination: "",
            aeTitle: "",
            skipVerification: false,
            useSimpleVerification: true,
            findscuPath: nil,
            storescuPath: nil
        )

        let result = manager.validationResult(for: settings)

        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.errors.count, 4)
        XCTAssertTrue(result.errors.contains { if case .emptyHost = $0 { return true } else { return false } })
        XCTAssertTrue(result.errors.contains { if case .invalidPort(0) = $0 { return true } else { return false } })
        XCTAssertTrue(result.errors.contains { if case .emptyDestinationAE = $0 { return true } else { return false } })
        XCTAssertTrue(result.errors.contains { if case .emptyAETitle = $0 { return true } else { return false } })
    }

    func testValidationReportsMalformedHostAndAETitles() {
        let settings = BackupSettings(
            hostAddress: "999.999.999.999",
            portNumber: 11112,
            aeDestination: "DEST WITH SPACE",
            aeTitle: "LOCAL@AE",
            skipVerification: false,
            useSimpleVerification: true,
            findscuPath: nil,
            storescuPath: nil
        )

        let result = manager.validationResult(for: settings)

        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.errors.count, 3)
        XCTAssertTrue(result.errors.contains {
            if case .invalidIPAddress("999.999.999.999") = $0 { return true }
            return false
        })
        XCTAssertTrue(result.errors.contains {
            if case .invalidDestinationAEFormat("DEST WITH SPACE") = $0 { return true }
            return false
        })
        XCTAssertTrue(result.errors.contains {
            if case .invalidAETitleFormat("LOCAL@AE") = $0 { return true }
            return false
        })
    }

    func testPersistAndLoadRoundTripsUpdatedSettings() {
        let settings = BackupSettings(
            hostAddress: "pacs.example.com",
            portNumber: 11112,
            aeDestination: "DEST_AE",
            aeTitle: "LOCAL_AE",
            skipVerification: true,
            useSimpleVerification: false,
            findscuPath: "/tmp/findscu",
            storescuPath: "/tmp/storescu"
        )

        manager.persistSettings(settings)
        let loaded = manager.loadSettings()

        XCTAssertEqual(loaded.hostAddress, settings.hostAddress)
        XCTAssertEqual(loaded.portNumber, settings.portNumber)
        XCTAssertEqual(loaded.aeDestination, settings.aeDestination)
        XCTAssertEqual(loaded.aeTitle, settings.aeTitle)
        XCTAssertEqual(loaded.skipVerification, settings.skipVerification)
        XCTAssertEqual(loaded.useSimpleVerification, settings.useSimpleVerification)
        XCTAssertEqual(loaded.findscuPath, settings.findscuPath)
        XCTAssertEqual(loaded.storescuPath, settings.storescuPath)
    }

    func testCaptureSettingsFromUIPreservesFallbackPortWhenFieldIsInvalid() {
        let fallback = BackupSettings(
            hostAddress: "old.example.com",
            portNumber: 11112,
            aeDestination: "OLD_DEST",
            aeTitle: "OLD_AE",
            skipVerification: false,
            useSimpleVerification: true,
            findscuPath: nil,
            storescuPath: nil
        )
        let portField = NSTextField()
        portField.stringValue = "not-a-port"

        let bindings = BackupSettingsUIBindings(
            hostField: nil,
            portField: portField,
            aeDestinationField: nil,
            aeTitleField: nil,
            skipVerificationCheckbox: nil,
            simpleVerificationCheckbox: nil
        )

        let captured = manager.captureSettingsFromUI(bindings, fallback: fallback)

        XCTAssertEqual(captured.portNumber, fallback.portNumber)
    }
}
