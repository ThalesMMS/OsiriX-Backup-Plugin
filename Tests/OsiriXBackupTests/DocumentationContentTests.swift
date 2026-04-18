import XCTest
import Foundation

/// Tests that verify the content of documentation files changed in the Swift-menu-name and
/// fresh-clone-setup PR.  Each test reads the relevant Markdown file from the repository root
/// and asserts that the updated wording, sections, and cross-references are present.
final class DocumentationContentTests: XCTestCase {

    // MARK: - Helpers

    /// Returns the absolute path to the repository root by walking up from this source file.
    private var repoRoot: URL {
        let fileURL = URL(fileURLWithPath: #filePath)
        let fallback = fileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let fileManager = FileManager.default
        var candidate = fileURL.deletingLastPathComponent()
        while true {
            let markers = ["Package.swift", ".git", "README.md"]
            if markers.contains(where: { marker in
                fileManager.fileExists(atPath: candidate.appendingPathComponent(marker).path)
            }) {
                return candidate
            }

            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path {
                return fallback
            }
            candidate = parent
        }
    }

    private func readFile(_ relativePath: String) throws -> String {
        let url = repoRoot.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    // MARK: - TestPlans.md

    func testTestPlansMenuEntryUsesLocalizedName() throws {
        let content = try readFile("Docs/TestPlans.md")
        // The PR updated the menu entry from "Backup DICOM" to the localized "Iniciar Backup DICOM".
        XCTAssertTrue(
            content.contains("Iniciar Backup DICOM"),
            "TestPlans.md must reference the localized menu entry 'Iniciar Backup DICOM'"
        )
    }

    func testTestPlansDoesNotContainOutdatedEnglishMenuEntry() throws {
        let content = try readFile("Docs/TestPlans.md")
        // The old plain English label "\"Backup DICOM\" menu entry" should no longer appear.
        // We check for the quoted form that was present in step 1 before the PR.
        XCTAssertFalse(
            content.contains("\"Backup DICOM\" menu entry"),
            "TestPlans.md should not contain the outdated English menu entry label"
        )
    }

    func testTestPlansInstallStepMentionsPluginsMenu() throws {
        let content = try readFile("Docs/TestPlans.md")
        // The install step should tell the tester to look under the *Plugins* menu.
        XCTAssertTrue(
            content.contains("Plugins"),
            "TestPlans.md install step must reference the Plugins menu"
        )
    }

    func testTestPlansContainsAllRequiredManualValidationSteps() throws {
        let content = try readFile("Docs/TestPlans.md")
        let requiredHeadings = [
            "Install and launch",
            "Configuration window smoke test",
            "findscu detection workflow",
            "Queue processing and progress",
            "Incremental verification",
            "Manifest export and reporting",
            "UI regression sweep"
        ]
        for heading in requiredHeadings {
            XCTAssertTrue(
                content.contains(heading),
                "TestPlans.md must contain the manual validation step: '\(heading)'"
            )
        }
    }

    func testTestPlansAutomatedSuiteTableIsPresent() throws {
        let content = try readFile("Docs/TestPlans.md")
        // The automated regression table should list the key test entry points.
        XCTAssertTrue(content.contains("FindscuLocatorTests"), "TestPlans.md must list FindscuLocatorTests")
        XCTAssertTrue(content.contains("OsiriXBackupCoreTests"), "TestPlans.md must list OsiriXBackupCoreTests")
    }

    func testTestPlansSwiftTestCommandIsDocumented() throws {
        let content = try readFile("Docs/TestPlans.md")
        XCTAssertTrue(
            content.contains("swift test"),
            "TestPlans.md must document the 'swift test' command for running automated checks"
        )
    }

    // MARK: - README.md – Repository Layout

    func testReadmeDocsDirectoryUsesCapitalD() throws {
        let content = try readFile("README.md")
        // The PR changed `docs/` (lower-case) to `Docs/` (upper-case) to match the real directory name.
        XCTAssertTrue(
            content.contains("`Docs/`"),
            "README.md repository layout must reference 'Docs/' with a capital D"
        )
    }

    func testReadmeDocsEntryListsExpectedFiles() throws {
        let content = try readFile("README.md")
        let expectedFiles = ["MigrationNotes.md", "ObjectiveCArchitecture.md", "TestPlans.md"]
        for file in expectedFiles {
            XCTAssertTrue(
                content.contains(file),
                "README.md Docs/ entry must mention '\(file)'"
            )
        }
    }

    // MARK: - README.md – Fresh-Clone Framework Setup section

    func testReadmeContainsFreshCloneSection() throws {
        let content = try readFile("README.md")
        XCTAssertTrue(
            content.contains("Fresh-Clone Framework Setup"),
            "README.md must contain a 'Fresh-Clone Framework Setup' section"
        )
    }

    func testReadmeFreshCloneSectionDescribesFrameworkSource() throws {
        let content = try readFile("README.md")
        // The section must tell users where to obtain OsiriXAPI.framework.
        XCTAssertTrue(
            content.contains("OsiriXAPI.framework"),
            "README.md fresh-clone section must mention OsiriXAPI.framework"
        )
        XCTAssertTrue(
            content.contains("/Applications/OsiriX.app/Contents/Frameworks/"),
            "README.md fresh-clone section must include the typical OsiriX framework path"
        )
    }

    func testReadmeFreshCloneSectionDescribesPlacementNextToPackageSwift() throws {
        let content = try readFile("README.md")
        // The user must place the framework beside Package.swift and Sources/.
        XCTAssertTrue(
            content.contains("Package.swift"),
            "README.md fresh-clone section must mention placing the framework beside Package.swift"
        )
        XCTAssertTrue(
            content.contains("Sources/"),
            "README.md fresh-clone section must mention placing the framework beside Sources/"
        )
    }

    func testReadmeFreshCloneSectionDocumentsFrameworkSearchPaths() throws {
        let content = try readFile("README.md")
        // The build setting that makes Xcode find the framework automatically should be documented.
        XCTAssertTrue(
            content.contains("FRAMEWORK_SEARCH_PATHS"),
            "README.md fresh-clone section must document the FRAMEWORK_SEARCH_PATHS build setting"
        )
        XCTAssertTrue(
            content.contains("$(PROJECT_DIR)"),
            "README.md fresh-clone section must document the $(PROJECT_DIR) search path value"
        )
    }

    func testReadmeFreshCloneSectionMentionsFrameworksAndLibraries() throws {
        let content = try readFile("README.md")
        // Fallback instruction: re-add the framework via Xcode's Frameworks and Libraries section.
        XCTAssertTrue(
            content.contains("Frameworks and Libraries"),
            "README.md fresh-clone section must mention the Frameworks and Libraries Xcode UI"
        )
    }

    func testReadmeFreshCloneSectionStatesFrameworkNotBundled() throws {
        let content = try readFile("README.md")
        XCTAssertTrue(
            content.contains("not bundled"),
            "README.md must state that OsiriXAPI.framework is not bundled in the repository"
        )
    }

    // MARK: - README.md – Building the Plugin (step 6 rewrite)

    func testReadmeBuildingStepMentionsIniciarBackupDICOM() throws {
        let content = try readFile("README.md")
        // After the PR, the Plugins menu items are listed separately after "Relaunch OsiriX."
        XCTAssertTrue(
            content.contains("Iniciar Backup DICOM"),
            "README.md building section must reference the 'Iniciar Backup DICOM' menu entry"
        )
    }

    func testReadmeBuildingStepMentionsConfiguracoesDeBackup() throws {
        let content = try readFile("README.md")
        XCTAssertTrue(
            content.contains("Configurações de Backup"),
            "README.md building section must reference the 'Configurações de Backup' menu entry"
        )
    }

    func testReadmeBuildingStepMentionsConfigurationWindowTitle() throws {
        let content = try readFile("README.md")
        // The PR added the expected window title for the configuration window.
        XCTAssertTrue(
            content.contains("Configuração de Backup DICOM"),
            "README.md must mention the configuration window title 'Configuração de Backup DICOM'"
        )
    }

    func testReadmeBuildingStepRelaunching() throws {
        let content = try readFile("README.md")
        // Step 6 should contain a "Relaunch OsiriX" instruction.
        XCTAssertTrue(
            content.contains("Relaunch OsiriX"),
            "README.md building section must include a 'Relaunch OsiriX' instruction"
        )
    }

    // MARK: - README.md – Development Tips

    func testReadmeDevelopmentTipsReferencesFreshCloneSetup() throws {
        let content = try readFile("README.md")
        // The updated tip should point readers back to the fresh-clone setup section rather than
        // giving standalone instructions.
        XCTAssertTrue(
            content.contains("see *Fresh-Clone Framework Setup* above"),
            "README.md Development Tips must reference the Fresh-Clone Framework Setup section"
        )
    }

    func testReadmeDevelopmentTipsMentionsOsiriXAPIFramework() throws {
        let content = try readFile("README.md")
        XCTAssertTrue(
            content.contains("OsiriXAPI.framework"),
            "README.md Development Tips must mention OsiriXAPI.framework"
        )
    }

    // MARK: - README.md – Structural / cross-reference sanity

    func testReadmeTestingAndValidationSectionLinksToDocsThatExist() throws {
        // The README links to Docs/TestPlans.md – verify the file actually exists in the repo.
        let testPlansURL = repoRoot.appendingPathComponent("Docs/TestPlans.md")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: testPlansURL.path),
            "Docs/TestPlans.md referenced in README.md must exist in the repository"
        )
    }

    func testReadmeDocsDirectoryExistsWithCapitalD() throws {
        // The PR changed the layout entry from docs/ to Docs/; the real directory should exist.
        let docsURL = repoRoot.appendingPathComponent("Docs")
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: docsURL.path, isDirectory: &isDir)
        XCTAssertTrue(exists && isDir.boolValue, "A 'Docs/' directory must exist at the repository root")
    }

    func testReadmeDoesNotReferenceOldLowercaseDocsInLayout() throws {
        let content = try readFile("README.md")
        // The repository-layout bullet should not still use the old `docs/` (lower-case) form.
        XCTAssertFalse(
            content.contains("- `docs/`"),
            "README.md must not contain the old lower-case `docs/` repository-layout entry"
        )
    }
}
