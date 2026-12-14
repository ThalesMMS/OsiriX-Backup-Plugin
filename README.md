# IsiX Backup

A backup plugin for **[IsiX DICOM Viewer](https://github.com/ThalesMMS/IsiX-DICOM-Viewer-macOS)**:
it sends the studies of the local database to a DICOM node (a PACS, a VNA, a
second archive), can query the node before and after sending, retries what failed and reports every study
that could not be backed up.

The plugin is a native `.isixplugin` bundle of IsiX plugin API version 1, written
in Swift against **IsiXPluginKit**. IsiX DICOM Viewer is the only supported host:
Horos is no longer maintained and OsiriX is no longer a target of this project
(see [`AGENTS.md`](AGENTS.md)).

## What it does

- **Back up all studies** of the local database, or **the studies selected** in
  the database window, from the plugins menu of the database window or from the
  backup window.
- **Destination from IsiX Locations.** The destination is one of the DICOM nodes
  configured in IsiX (Settings › Locations) with Send on. IsiX opens the
  associations itself, with the node's transfer syntax and TLS settings; the
  plugin needs no DCMTK tools of its own.
- **Verification before sending** (C-FIND through IsiX, needs Query/Retrieve on the node):
  - *Skip studies the destination already has* — a study-level query; a study
    is skipped when the node holds at least as many instances as the local study.
  - *Compare series and send only what is missing* — a series-level query; only
    the series the node lacks, or holds fewer instances of, are sent.
  - *Send every study* — no query.
- **Check after sending** (optional): the node is queried again, and a study the
  node does not hold completely is reported as failed and tried again.
- **Retries** up to 1–10 attempts per study, with a growing delay; 1–4 studies
  are processed at the same time. A run can be paused, resumed and stopped; it
  stops on its own when the destination becomes unusable.
- **Full, incremental and differential backups.** Each destination has its own
  history. Full runs consider every study in scope, subject to the verification
  choice. A successful full run of **all** studies sets the differential baseline.
  A selection, failed run or interrupted run never replaces that baseline.
  Choose *Full* and *Send every study* to force a complete transfer.
- **Incremental** sends new and changed instances since the last successful
  backup of each study. **Differential** resends all local changes since the
  full baseline, including edits reverted since the last transfer. Without the
  relevant baseline every local instance is eligible. Unchanged studies in
  these modes bypass the node. Run a full check to look for remote losses.
  *Forget* clears both baselines for the selected node.
- **Automatic backups** use the selected mode for all studies while IsiX is
  open. Choose daily, weekly, monthly or a numeric five-field cron expression.
  For example, `0 2 * * 1-5` runs at 02:00 on weekdays. The fields are minute,
  hour, day of month, month and weekday (Sunday 0 or 7). Lists, ranges and
  steps are supported. Restricted day fields use OR. Times follow the local
  calendar. A missing date such as February 31 is skipped. A rule without a
  next run displays a warning. Runs never overlap.
- **Progress and reports.** The window shows elapsed time, successful instances,
  source bytes and average MB/s including hashing, pauses, queries and retries.
  The counters advance when a study finishes. A notice appears after two
  minutes without a completed study. Use *Export* for CSV, JSON (including
  SHA-256 manifests) or HTML. Treat reports as sensitive because they include
  study UIDs and diagnostic messages.

### Integrity, duplicate handling and local copies

The plugin streams each local file through SHA-256 before planning and rechecks
the local files after a transfer. A repeated frame or identical copy of the same
SOP Instance UID is sent once per study. Conflicting files with one UID fail the
study. A recorded change takes precedence over matching remote counts.
Older count-only history cannot prove an instance is unchanged.

IsiXPluginKit API 1 exposes C-FIND at study and series levels. These queries
cannot compare file hashes or enumerate remote SOPs. Remote counts can match
even when contents differ. A missing count cannot prove completeness, so the
preflight includes the study or series and a postflight without counts reports
a verification failure. No files are deleted from the destination.

**Keep lossless local copies** is off by default. It writes one gzip file per
distinct SHA-256 under `~/Library/Application Support/IsiXBackup/Compressed/`,
including files skipped on the network. Each copy is decompressed and checked
against the original digest. To recover a file, expand `<sha256>.dcm.gz` with
a gzip reader and compare the result with the digest in its name. Copies contain
patient information, are unencrypted and remain until manually removed. Plan
for disk space. Network compression follows the transfer syntax of the IsiX node.

### When something fails

A backup never fails silently.

- **A study is all or nothing.** If the destination refuses any file of a study,
  or does not hold the whole study when it is checked afterwards, the study
  counts as failed, with how many of its files were sent. Retryable errors trigger another attempt.
  The node may receive some files again.
- **The run is best-effort.** A failed study does not stop the others. The run
  stops early only when nothing else could succeed: the destination was removed
  from Locations or turned off, or the plugin lost a permission.
- **Every failed study is listed** in the window, with its step (reading the
  database, querying, sending, checking), the reason given by IsiX or the
  destination, and the number of attempts. *Copy Report* puts the whole report
  on the clipboard; a run that ends with failures also says so in an alert.
- **Settings that cannot be read are kept**, renamed
  `settings.unreadable-<date>.json`, and the window says so, instead of being
  replaced silently.

## Requirements

- macOS 15 or later.
- IsiX DICOM Viewer 6.0 or later (plugin API version 1), outside the Mac App
  Store edition (which does not load plugins).
- To build: Xcode 16 or later. The IsiXPluginKit SDK is in [`SDK/`](SDK/)
  (IsiX DICOM Viewer 6.0.8, API 1, kit 1.0.0).

## Building and installing

```bash
script/build.sh                              # Debug, this Mac's architecture
script/build.sh --configuration Release      # Release, arm64 and x86_64
```

The bundle is written to `build/Products/<configuration>/IsiXBackup.isixplugin`,
signed ad hoc and checked by `script/verify_bundle.py` the way IsiX checks it
before loading it. Quit IsiX, then:

```bash
script/install.py install build/Products/Release/IsiXBackup.isixplugin
```

which installs it into `~/Library/Application Support/IsiX/Plugins/`. Start
IsiX again; the plugin appears in the Plugins window and its commands in the
plugins menu of the database window:

- **IsiX Backup…** — the backup window
- **IsiX Backup: Back Up All Studies**
- **IsiX Backup: Back Up Selected Studies**

`script/run-isolated.sh` starts IsiX with a disposable home folder for testing.

## Using it

1. In IsiX, add the destination in Settings › Locations, with **Send** on, and
   **Query/Retrieve** on if you want verification.
2. Open **IsiX Backup…**, choose the destination and the verification, and click
   **Back Up All Studies** or **Back Up Selection**.
3. Follow the progress in the window. At the end, the status line says how many
   studies were sent, were already on the destination, or failed.

The settings and the history of backups are kept in
`~/Library/Application Support/IsiXBackup/` (`settings.json`, `history.json`,
both plain JSON), not in IsiX's preferences. The folder is private to the user (`0700`,
files `0600`), since the history names studies by their UIDs; if it cannot be
made private, the plugin keeps nothing on disk and the window says so. The plugin logs with the unified log, subsystem
`com.thalesmms.isix.backup` (Console.app, or
`log stream --predicate 'subsystem == "com.thalesmms.isix.backup"'`).

## Repository layout

| Path | Contents |
| --- | --- |
| `Sources/IsiXBackupCore/` | The engine, independent of IsiXPluginKit: settings, run state, C-FIND evaluation, planning, reports |
| `Sources/IsiXBackupPlugin/` | The `.isixplugin` side: entry class, IsiXPluginKit adapters, window, localized resources |
| `Tests/IsiXBackupCoreTests/` | Unit tests of the core (`swift test`) |
| `Config/` | Build settings, `Info.plist` (API version, capabilities, entry class), exported symbols |
| `SDK/` | The IsiXPluginKit SDK |
| `script/` | Build, verification, SDK check, install and isolated-run scripts |
| `Docs/` | [Architecture](Docs/Architecture.md), [test plans](Docs/TestPlans.md) and [migration notes](Docs/MigrationNotes.md) |

## Testing

```bash
swift test
```

runs the core's tests without IsiX. The manual checks in IsiX are in
[`Docs/TestPlans.md`](Docs/TestPlans.md).

## Coming from the OsiriX plugin

Version 2 replaces the OsiriX/Horos plugin (`OsiriXBackup.osirixplugin`, 1.x). See
[`Docs/MigrationNotes.md`](Docs/MigrationNotes.md) for what changed.

## License

Copyright © 2024–2026 Thales Matheus Mendonça Santos.

IsiX Backup is free software: you can redistribute it and/or modify it under the terms of the GNU Lesser General
Public License as published by the Free Software Foundation, version 3 of the License (LGPL-3.0-only). It is
distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. The notice is in [`LICENSE`](LICENSE), the text of the licence
in [`COPYING.LESSER`](COPYING.LESSER) and the text of the GNU General Public License, which it incorporates, in
[`COPYING`](COPYING). Revisions published before 2026-12-07 were under the GNU General Public License, version 3 or
later, and those before 2026-11-25 under the MIT licence.

The IsiXPluginKit SDK in `SDK/` is distributed under
the GNU LGPL version 3 (see `SDK/COPYING.LESSER`).
