# AGENTS.md

Guidance for people and coding agents working in this repository.

## Product focus: IsiX DICOM Viewer only

**This project is a backup plugin for [IsiX DICOM Viewer](https://github.com/ThalesMMS/IsiX-DICOM-Viewer-macOS).
From now on, IsiX DICOM Viewer is the only supported host.**

- **Horos** is no longer maintained upstream. Do not add, fix or test code paths
  for Horos.
- **OsiriX** (and OsiriX MD) is no longer of interest to this project. Do not
  add, fix or test code paths for OsiriX, and do not reintroduce
  `OsiriXAPI.framework`, `PluginFilter`, `DicomDatabase`, `DicomStudy`,
  `.osirixplugin`/`.horosplugin` bundles or the legacy Info.plist keys
  (`pluginType`, `MenuTitles`).
- The plugin is a native **`.isixplugin` bundle of plugin API version 1**, written
  in Swift against **IsiXPluginKit**, the framework the application provides to
  its plugins. It is not built with the IsiXLegacyBridge porting kit.

## How the plugin talks to IsiX

Only through IsiXPluginKit; never through private classes of the application.

| Need | Kit API | Capability in `Config/Info.plist` |
| --- | --- | --- |
| List local studies, their series and images | `IsiXDatabase` (`studies(matching:)`, `series(inStudy:)`, `images(inSeries:)`) | `database.read` |
| Send studies to the destination | `IsiXNetwork.send(_:to:)` | `network.send` |
| Check what the destination already has (C-FIND) | `IsiXNetwork.find(_:on:)` | `network.query` |

- The destination is a DICOM node the user configured in IsiX's **Locations**
  (with Send and Query/Retrieve on). The plugin names it by its `id`
  (`AETITLE@host:port`), never by an address it collects itself, and the
  application opens the associations with the node's own transfer syntax and
  TLS settings. No DCMTK command-line tool (`storescu`, `findscu`) is needed or
  used.
- `IsiXDatabase` and the plugin entry class are on the main actor. Long work
  runs in `context.startTask(named:_:)`; it hops to the main actor only for
  database reads, and uses the `async` network calls.
- Declare a capability in `Config/Info.plist` before using the API that needs it;
  an undeclared one throws `IsiXPluginError.capabilityNotDeclared`.
- The plugin keeps its own files (settings, backup history) in its own folder
  under `~/Library/Application Support/IsiXBackup/`, never in the application's
  preferences, and never in a world-readable temporary folder.

The plugin API is documented in `SDK/README.md` (shipped with the SDK) and in the
plugin template, [IsiXPluginTemplate](https://github.com/ThalesMMS/IsiXPluginTemplate).

## Layout

- `Sources/IsiXBackupCore/` – the backup engine and everything testable without
  the application: settings, the run state machine, remote verification,
  error reporting, history. It does **not** import IsiXPluginKit; the engine
  reaches the database and the network through the `BackupCatalog` and
  `BackupTransport` protocols.
- `Sources/IsiXBackupPlugin/` – the `.isixplugin` side: the entry class
  (`IsiXBackupPlugin`), the IsiXPluginKit adapters for the core's protocols, the
  window, and the localized resources.
- `Config/` – build settings, `Info.plist` (API version, capabilities, entry
  class), the empty exported-symbols list.
- `SDK/` – the IsiXPluginKit SDK the plugin is compiled against (checked by
  `script/sdk.py check`).
- `script/` – build, bundle verification, SDK check and install scripts from
  the plugin template.
- `Tests/IsiXBackupCoreTests/` – unit tests of the core (`swift test`).

## Build and test

```bash
swift test                                   # core unit tests, no IsiX needed
script/build.sh                              # Debug .isixplugin, this Mac's architecture
script/build.sh --configuration Release      # Release, arm64 + x86_64
script/install.py install                    # into ~/Library/Application Support/IsiX/Plugins/
```

A change is done when `swift test` passes **and** `script/build.sh` builds and
verifies the bundle without warnings.

## Conventions

- Swift 6 with complete concurrency checking. No `DispatchQueue.main.sync`; no
  manual `lock()`/`unlock()` pairs (use `Mutex`/`withLock` or an actor).
- Every user-facing string goes through `L10n` and exists in both
  `en.lproj` and `pt-BR.lproj`; log messages stay in English.
- The line IsiX's plugin manager shows under the plugin's name
  (`CFBundleGetInfoString`) is in `InfoPlist.strings` of both languages, in
  `Sources/IsiXBackupPlugin/Resources/<language>.lproj`.
- Transfer failures are never only logged: they reach the run's report and the
  window.
- Do not write patient data (names, IDs) to logs at the default level; use the
  Study Instance UID.
- Issues are resolved with a commit that references them, pushed to `main`, and
  the issue closed.
