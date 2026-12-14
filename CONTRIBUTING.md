# Contributing

Thank you for helping improve IsiX Backup, the backup plugin for IsiX DICOM Viewer. IsiX DICOM Viewer is the only supported host: do not add code for Horos or OsiriX (see [`AGENTS.md`](AGENTS.md)). This project touches DICOM transfer, backup validation, and logging paths, so small changes should still be tested carefully and described with enough context for maintainers to reproduce the result.

## Development Setup

Follow the setup flow in [`README.md`](README.md):

1. Clone the repository. The IsiXPluginKit SDK is already in `SDK/`.
2. Install Xcode 16 or later (Swift 6).
3. Run the automated test suite and build the plugin:

```bash
swift test
script/build.sh
```

For host-level validation, install the bundle into a test IsiX DICOM Viewer (`script/install.py install`, or `script/run-isolated.sh` for a disposable home folder) and follow the manual scenarios in [`Docs/TestPlans.md`](Docs/TestPlans.md).

## Contribution Workflow

- Open an issue before starting non-trivial work, especially changes that affect backup behavior, PACS communication, credential handling, integrity validation, or generated reports.
- Keep pull requests focused on one change at a time.
- Include the test commands or manual validation steps you ran.
- Update README or files under `Docs/` when behavior, setup, configuration, or troubleshooting guidance changes.
- Avoid committing generated reports, local Xcode user state, real logs, real DICOM exports, or environment-specific configuration.

## Useful Bug Reports

When reporting a reproducible problem, include:

- IsiX DICOM Viewer version
- macOS version
- Plugin version or commit SHA
- Build path: `script/build.sh`, Swift package test, or installed plugin bundle
- Steps to reproduce
- Expected behavior and actual behavior
- Relevant sanitized excerpts of the plugin's log (`log show --predicate 'subsystem == "com.thalesmms.isix.backup"' --last 1h`)
- Destination type if relevant, such as test PACS, staging storage, or mock service
- Whether the destination node has Send and Query/Retrieve on in IsiX Locations

Keep log excerpts short and remove local hostnames, usernames, network paths, AE titles, study identifiers, and any operational details that should not be public.

## Pull Requests

Before opening a PR:

- Run `swift test`.
- Run `script/build.sh` when the change touches the plugin side, resources, or IsiXPluginKit usage; it must build without warnings.
- Add or update tests for the engine, planning, C-FIND evaluation, settings or other logic changes.
- Link the related issue and complete `.github/PULL_REQUEST_TEMPLATE.md` with a brief summary.
- Describe any manual validation performed in IsiX DICOM Viewer.
- Call out known limitations, skipped tests, or areas that require maintainer validation with a real IsiX DICOM Viewer installation.

## Data Safety

Do not include protected health information (PHI), patient identifiers, real DICOM metadata, credentials, access tokens, private certificates, production AE titles, production PACS hostnames, sensitive network paths, or unsanitized logs in public issues, pull requests, commits, screenshots, generated reports, or test artifacts.

Use synthetic DICOM data, anonymized fixtures, and sanitized logs. If a report cannot be explained without sensitive details, follow [`SECURITY.md`](SECURITY.md) or ask maintainers for a private reporting path before sharing artifacts.
