# Migrating from the OsiriX plugin (1.x) to IsiX Backup (2.0)

IsiX Backup 2.0 is a native IsiX DICOM Viewer plugin (`.isixplugin`, plugin API
version 1). It replaces the OsiriX/Horos plugin `OsiriXBackup.osirixplugin`,
which is no longer developed: Horos is unmaintained and OsiriX is not a target
of this project any more.

## What changed for users

| 1.x (OsiriX) | 2.0 (IsiX) |
| --- | --- |
| Host, port, called and calling AE typed in the plugin window | The destination is a node of **IsiX Settings › Locations** with Send on (and Query/Retrieve for verification); IsiX's own AE title is the calling AE |
| `storescu` and `findscu` of DCMTK found on disk (Homebrew, bundled copy) | No external tool: IsiX sends and queries through its own DICOM stack, with the node's transfer syntax and TLS settings |
| *Pular verificação* / *Usar verificação simplificada* | *Send every study* / *Skip studies the destination already has* (study level) / *Compare series and send only what is missing* (series level), plus *Check the destination after sending* |
| Settings in OsiriX's preferences (`OsiriXBackupHostAddress`, …) | `~/Library/Application Support/IsiXBackup/settings.json` |
| Menu *Plugins › Iniciar Backup DICOM*, *Configurações de Backup* | Plugins menu of the database window: *IsiX Backup…*, *Back Up All Studies*, *Back Up Selected Studies* |
| 2 transfers at a time, 3 attempts | 1–4 studies at a time, 1–10 attempts, chosen in the window |

The 1.x settings are not imported: configure the destination in Locations and
choose it in the window once.

## What changed in the code

- `PluginFilter`, `DicomDatabase`, `DicomStudy`, Core Data contexts and
  key-value lookups are gone. The plugin reads the database through
  `IsiXDatabase` and sends and queries through `IsiXNetwork`; everything the kit
  returns is a `Sendable` copy.
- The engine (`Sources/IsiXBackupCore`) does not import IsiXPluginKit; it reaches
  the database and the network through the `BackupCatalog` and
  `BackupTransport` protocols, so it is tested with fakes (`swift test`).
- `FindscuLocator`, `StorescuLocator`, `DCMTKStudySender`, `AsyncProcessRunner`
  and the `findscu` output parser are removed: C-FIND answers arrive as
  attributes by DICOM keyword (`NumberOfStudyRelatedInstances`,
  `NumberOfSeriesRelatedInstances`), read by `RemoteInventory`.
- The god file `OsiriXBackupCore.swift` (cache manager, transfer queue,
  integrity validator, compression) is removed; the new code has one
  responsibility per file.
- Of the 1.x "Advanced" layer, which the 1.x controller never called:
  - incremental backup is wired in: `BackupHistory` records, per destination,
    the studies backed up and their instance counts, and the engine skips
    unchanged studies when *Skip studies unchanged since their last backup
    here* is on;
  - scheduling is wired in as a daily automatic backup (`BackupSchedule`);
  - the history is plain `Codable` JSON (`history.json`); the 1.x
    `NSKeyedArchiver` file, archived without secure coding, is neither read
    nor written;
  - compression, deduplication, the real-time monitor (whose CPU and memory
    figures were placeholders) and the "smart scheduling" heuristics (which only
    logged) are removed: IsiX performs the transfer with the node's transfer
    syntax, so the plugin no longer compresses, fingerprints or measures files.

## From IsiX Backup 2.0 to 2.1

The previous sections describe 2.0. Version 2.1 adds per-file SHA-256,
instance-level selection, differential history, optional local gzip copies,
weekly, monthly and cron schedules, live throughput and three report formats.
The old incremental checkbox migrates to the incremental mode and old schedules
remain daily. A count-only record gets a fresh manifest on the next backup.
A node without counts can no longer pass a completeness check.
