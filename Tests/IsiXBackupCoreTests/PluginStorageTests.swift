import Foundation
import Testing
@testable import IsiXBackupCore

@Suite struct PluginStorageTests {
    let fileManager = FileManager.default

    func permissions(_ url: URL) throws -> Int16 {
        try #require((try fileManager.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.int16Value)
    }

    func scratch() throws -> URL {
        let url = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func newFolderIsPrivate() throws {
        let root = try scratch()
        defer { try? fileManager.removeItem(at: root) }
        let storage = try PluginStorage.prepare(directory: root.appendingPathComponent("a/IsiXBackup"))
        #expect(try permissions(storage.directory) == 0o700)
    }

    @Test func existingFolderAndFilesAreTightened() throws {
        let root = try scratch()
        defer { try? fileManager.removeItem(at: root) }
        let folder = root.appendingPathComponent("IsiXBackup")
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        let file = folder.appendingPathComponent("history.json")
        try Data("{}".utf8).write(to: file)
        try fileManager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)

        _ = try PluginStorage.prepare(directory: folder)
        #expect(try permissions(folder) == 0o700)
        #expect(try permissions(file) == 0o600)
    }

    @Test func symbolicLinkIsRefused() throws {
        let root = try scratch()
        defer { try? fileManager.removeItem(at: root) }
        let elsewhere = root.appendingPathComponent("public")
        try fileManager.createDirectory(at: elsewhere, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o777])
        let link = root.appendingPathComponent("IsiXBackup")
        try fileManager.createSymbolicLink(at: link, withDestinationURL: elsewhere)
        #expect(throws: PluginStorage.StorageError.notAPrivateFolder(link.path)) {
            try PluginStorage.prepare(directory: link)
        }
        #expect(try permissions(elsewhere) == 0o777)
    }

    @Test func storesWriteFilesForTheUserOnly() throws {
        let root = try scratch()
        defer { try? fileManager.removeItem(at: root) }
        let storage = try PluginStorage.prepare(directory: root.appendingPathComponent("IsiXBackup"))
        try BackupSettingsStore(fileURL: storage.settingsURL).save(BackupSettings())
        try BackupHistoryStore(fileURL: storage.historyURL).save(BackupHistory())
        #expect(try permissions(storage.settingsURL) == 0o600)
        #expect(try permissions(storage.historyURL) == 0o600)
    }
}
