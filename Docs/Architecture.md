# Architecture

IsiX Backup is a native IsiX DICOM Viewer plugin: a `.isixplugin` bundle of plugin
API version 1, written in Swift 6 against IsiXPluginKit. It has two layers,
compiled into one module (`IsiXBackup`) by `IsiXBackup.xcodeproj`:

```
IsiX DICOM Viewer
   │  IsiXPluginKit (IsiXPluginContext, IsiXDatabase, IsiXNetwork, IsiXTask)
   ▼
Sources/IsiXBackupPlugin           main actor
   IsiXBackupPlugin ── BackupController ── BackupWindowController
                          │  KitBackupCatalog / KitBackupTransport / KitErrorMapping
                          ▼
Sources/IsiXBackupCore             no IsiXPluginKit; `swift test`
   BackupEngine (actor) ── BackupPlanner ── RemoteInventory
        │ BackupCatalog / BackupTransport (protocols)
   BackupSettings(+Store) · BackupSchedule · BackupHistory(+Store) · PluginStorage
   BackupReport · BackupReportFormatter · BackupSetupError · PauseGate · L10n
```

## Plugin layer (`Sources/IsiXBackupPlugin`)

- **`IsiXBackupPlugin`** — the entry class named by `NSPrincipalClass`
  (`IsiXBackup.IsiXBackupPlugin`). `activate(with:)` points `L10n` at the
  plugin's bundle and registers three commands in the database window's plugins
  menu (`placement: .database`); `deactivate()` shuts the controller down.
- **`BackupController`** (`@MainActor`) — owns the settings, the history, the
  schedule timer, the window and the run in progress. To start a run it lists
  the destinations (`IsiXNetwork.nodes()`), validates the chosen one
  (`BackupSetupError.validatedDestination`), reads the studies
  (`IsiXDatabase.studies(matching:)` or `selectedStudies()`), and runs a
  `BackupEngine` inside `IsiXPluginContext.startTask`, so IsiX shows it as a task
  and cancels it when the plugin is deactivated. Events of the engine come back
  through its `AsyncStream`, consumed on the main actor; the report is recorded
  in the history at the end.
- **`KitAdapters`** — `KitBackupCatalog` reads a study's series and images on the
  main actor (collecting SOP Instance UIDs and file URLs);
  `KitBackupTransport` sends (`IsiXSendRequest` of studies or series) and runs
  C-FINDs at the study or series level with the kit's `async` calls.
  `KitErrorMapping` turns `IsiXPluginError` into `BackupServiceError`.
- **`BackupWindowController`** — the window, built in code; it renders a
  `BackupWindowState` and forwards the user's actions to the controller.
- **Resources** — `en.lproj` and `pt-BR.lproj/Localizable.strings`.

Capabilities (`Config/Info.plist`): `database.read`, `network.send`,
`network.query`.

## Core layer (`Sources/IsiXBackupCore`)

- **`BackupEngine`** — an actor that backs up a list of studies to one
  destination. Each study, in a child task (at most `maxConcurrentStudies` at a
  time): wait at the `PauseGate`, read the local contents, skip it if
  unchanged in a delta run, query the destination and plan
  (`BackupPlanner`), send, optionally query again to check, and retry with
  a growing delay on retryable failures. A failure that no study can get past
  (destination unusable, permission missing) stops the run. Cancelling the
  calling task stops it; studies in flight finish their current step.
- **`Inventory`** streams files into SHA-256 digests, collapses repeated frames
  and rejects conflicting SOPs. The kit sends the selected file URLs. Local
  hashes are checked again after sending. `CompressedCopy` verifies gzip files
  before moving them into the private content-addressed store.
- **`BackupHistory`** stores the latest manifest and a separate complete-run
  baseline by node. Differential runs consider both snapshots so a revert
  since the last send is also captured.
- **`BackupSchedule`** computes local calendar dates, including five-field cron.
- **`ReportExport`** writes structured JSON, quoted CSV and escaped HTML.
- **`RemoteInventory`** — reads C-FIND answers (attributes by DICOM keyword,
  `NumberOfStudyRelatedInstances` / `NumberOfSeriesRelatedInstances`) into
  `RemotePresence`, tolerating padding, signs, multi-valued and missing counts
  and nodes that ignore the filter.
- **`BackupPlanner`** — decides `skip`, `sendStudy` or `sendSeries`, and whether a
  study is complete on the destination.
- **`BackupReport`** / **`BackupReportFormatter`** — what happened to each study,
  and its text for the window, the clipboard and the log (no patient names).
- **Persistence** — `PluginStorage` keeps `~/Library/Application Support/IsiXBackup/`
  private (`0700`, files `0600`); `BackupSettingsStore` and `BackupHistoryStore`
  write plain JSON atomically and keep an unreadable file aside instead of
  overwriting it.

## Concurrency

- Kit objects that live on the main actor (`IsiXDatabase`, the context, the
  window) are only touched there; the engine reaches the database through
  `await MainActor.run`, and the network through `async` calls that do not
  block the main thread.
- Run state is isolated in the `BackupEngine` actor; child tasks touch only
  `Sendable` values. The only lock is the `Mutex` of `PauseGate`, never held
  across an `await`; continuations are resumed outside it.
- The schedule timer is on the main run loop and does no I/O.

## History

Versions 1.x were an OsiriX/Horos plugin (`PluginFilter`, `OsiriXAPI`, DCMTK's
`storescu`/`findscu` run as processes). They are described in Git history only;
see [`MigrationNotes.md`](MigrationNotes.md) for what changed.
