# IsiX Backup test plans

## Automated

```bash
swift test
```

runs the unit tests of `Sources/IsiXBackupCore` (`Tests/IsiXBackupCoreTests`),
without IsiX. `script/build.sh` builds the bundle and checks it the way IsiX
does before loading it.

| Suite | Covers |
| --- | --- |
| `BackupEngineTests` | The run's state machine against fakes of the database and the destination: each verification mode, retries and their limit, errors that are not retried, partial sends, the check after sending, stopping when the destination is unusable, the concurrency limit, pause/resume, cancelling a paused run, the event stream, one run per engine |
| `AdvancedBackupTests`, `RecurrenceTests` | SHA-256, gzip round trip and corruption, selection by SOP, same-size edits, baseline persistence, exports, migrated settings and calendar rules |
| `PauseGateTests` | Waiting, resuming, releasing many waiters, opening for good |
| `ErrorClassificationTests` | Which errors are retried and which stop the run |
| `RemoteInventoryFixtureTests` | C-FIND answers from `Fixtures/cfind/` (match, no match, no counts, malformed and multi-valued counts, other studies, duplicates, series level) and the decisions taken from them |
| `BackupPlannerTests`, `IncrementalBackupTests` | What to send; incremental skipping |
| `BackupSetupTests` | Which destinations a run can start with, and the messages otherwise |
| `BackupSettingsTests`, `BackupHistoryTests`, `BackupScheduleTests`, `PluginStorageTests` | Persistence, recovery of unreadable files, permissions, the daily schedule |
| `BackupReportFormatterTests`, `LocalizationTests` | The report text; English/Portuguese parity |

`swift test --sanitize=thread` runs the same suites under Thread Sanitizer.

## Manual, in IsiX DICOM Viewer

Use synthetic or anonymized studies and a test node (for example an Orthanc or a
second IsiX on another port), never a production PACS.

1. **Install.** `script/build.sh --configuration Release`, quit IsiX,
   `script/install.py install build/Products/Release/IsiXBackup.isixplugin`,
   start IsiX. The Plugins window lists *IsiXBackup* as loaded; the plugins menu
   of the database window has *IsiX Backup…*, *Back Up All Studies* and *Back Up
   Selected Studies*.
2. **No destination.** With no node with Send on in Locations, the window says
   so and the backup buttons are disabled. Add a node, click *Refresh*: it is
   listed and selected.
3. **Settings persist.** Change the destination, verification, attempts and
   studies at a time; quit and restart IsiX: the window shows the same values
   (`~/Library/Application Support/IsiXBackup/settings.json`).
4. **Send every study.** Choose *Send every study*, uncheck the check after
   sending, back up a selection of two studies: both are sent; the node holds them.
5. **Skip what is there.** Choose *Skip studies the destination already has*, back
   up the same selection: both are reported as already on the destination and
   nothing is sent.
6. **Series level.** Delete one series of a study on the node, choose *Compare
   series and send only what is missing*, back up the study: only that series is
   sent (check the node's log), and the check after sending passes.
7. **Query/Retrieve off.** Turn Query/Retrieve off for the node and start a
   backup with verification: the backup does not start and says why.
8. **Failure and retry.** Stop the node during a run: the studies in flight are
   tried again and, after the last attempt, reported as failed; the status line
   counts them.
9. **Destination removed.** Remove the node from Locations during a run: the run
   stops by itself and says why.
10. **Pause, resume, stop.** During a run of many studies, *Pause* holds new
    studies back, *Resume* continues, *Stop* ends the run after the studies in
    progress, and the status line says how many were processed.
11. **Incremental.** Choose *Incremental*,
    back up a selection twice: the second run skips every study without querying
    the node. Add an image to one study and run again: only that study is
    checked and sent. *Forget* makes the next run check every study.
12. **Automatic backup.** Enable *Daily* with a time two
    minutes ahead: the window shows the next automatic backup, the run starts
    at that time, and the next one is set for the following day.
13. **Quit during a run.** Quit IsiX while a backup runs: it quits without
    hanging.
14. **Differential.** Run Full for all synthetic studies, edit one instance,
    then run Incremental followed by Differential twice. The edited file is
    eligible in both differential runs. A successful new full run resets this.
15. **Local copies.** Enable gzip copies. Expand a copy and verify its SHA-256
    against the file name and the original. Disable copies and confirm retention.
16. **Reports.** Export all three formats for a run with one failure. Compare
    counts, file sizes and failure details. Check private file permissions.
17. **Schedule.** Try weekly, monthly and cron in both languages. Verify the
    next date, an invalid expression and a trigger while a run is busy.
