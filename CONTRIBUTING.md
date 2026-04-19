# Contributing

Thank you for helping improve the OsiriX Backup Plugin. This project touches DICOM transfer, backup validation, and logging paths, so small changes should still be tested carefully and described with enough context for maintainers to reproduce the result.

## Development Setup

Follow the setup flow in [`README.md`](README.md):

1. Clone the repository.
2. Copy `OsiriXAPI.framework` from an installed OsiriX application or the OsiriX plugin SDK into the project root, beside `Package.swift`. This framework is a local dependency and is intentionally ignored by git.
3. Install Xcode and command line tools that support Swift 5.9 or newer.
4. Run the automated test suite:

```bash
swift test
```

For host-level validation, build `OsiriXTestPlugin.xcodeproj`, install the resulting plugin bundle into a staging OsiriX environment, and follow the manual scenarios in [`Docs/TestPlans.md`](Docs/TestPlans.md).

## Contribution Workflow

- Open an issue before starting non-trivial work, especially changes that affect backup behavior, PACS communication, credential handling, integrity validation, or generated reports.
- Keep pull requests focused on one change at a time.
- Include the test commands or manual validation steps you ran.
- Update README or files under `Docs/` when behavior, setup, configuration, or troubleshooting guidance changes.
- Avoid committing generated reports, local Xcode user state, real logs, real DICOM exports, or environment-specific configuration.

## Useful Bug Reports

When reporting a reproducible problem, include:

- OsiriX or OsiriX MD version
- macOS version
- Plugin version or commit SHA
- Build path: Xcode build, Swift package test, or installed plugin bundle
- Steps to reproduce
- Expected behavior and actual behavior
- Relevant sanitized excerpts from `~/Library/Logs/OsiriXBackup.log`
- Destination type if relevant, such as test PACS, staging storage, or mock service
- Whether `findscu` and other DCMTK utilities are bundled, installed on `$PATH`, or configured manually

Keep log excerpts short and remove local hostnames, usernames, network paths, AE titles, study identifiers, and any operational details that should not be public.

## Pull Requests

Before opening a PR:

- Run `swift test`.
- Build the Xcode project when the change touches plugin integration, resources, or `OsiriXAPI` usage.
- Add or update tests for queueing, integrity validation, `findscu` discovery, or other logic changes where practical.
- Link the related issue and complete `.github/PULL_REQUEST_TEMPLATE.md` with a brief summary.
- Describe any manual validation performed in OsiriX.
- Call out known limitations, skipped tests, or areas that require maintainer validation with a real OsiriX installation.

## Data Safety

Do not include protected health information (PHI), patient identifiers, real DICOM metadata, credentials, access tokens, private certificates, production AE titles, production PACS hostnames, sensitive network paths, or unsanitized logs in public issues, pull requests, commits, screenshots, generated reports, or test artifacts.

Use synthetic DICOM data, anonymized fixtures, and sanitized logs. If a report cannot be explained without sensitive details, follow [`SECURITY.md`](SECURITY.md) or ask maintainers for a private reporting path before sharing artifacts.
