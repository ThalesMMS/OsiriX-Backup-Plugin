# Support

Use this guide to choose the right place for questions, bug reports, and feature requests.

## First-Line Resources

- Setup, build, configuration, deployment, and troubleshooting: [`README.md`](README.md)
- How the plugin is built: [`Docs/Architecture.md`](Docs/Architecture.md)
- Moving from the OsiriX plugin (1.x): [`Docs/MigrationNotes.md`](Docs/MigrationNotes.md)
- Scope: IsiX DICOM Viewer only; Horos and OsiriX are not supported ([`AGENTS.md`](AGENTS.md))
- Automated and manual validation scenarios: [`Docs/TestPlans.md`](Docs/TestPlans.md)

## GitHub Issues

Use GitHub Issues for:

- Reproducible bugs
- Well-scoped feature requests
- Documentation gaps that block setup, testing, or deployment
- Regression reports tied to a specific plugin version or commit

Before opening an issue, check `README.md` and include the environment and reproduction details requested in [`CONTRIBUTING.md`](CONTRIBUTING.md).

## Usage Questions

General usage questions, deployment planning, and environment-specific troubleshooting are better suited for GitHub Discussions if they are enabled for the repository. If Discussions are not available, open a GitHub Issue only when the question is tied to a specific reproducible failure or documentation gap.

## Private or Sensitive Support

Do not post PHI, patient identifiers, real DICOM metadata, credentials, access tokens, production PACS details, private network paths, screenshots containing patient data, or unsanitized log files in public support requests.

Any support request that requires sensitive patient, credential, or production-environment details should be handled privately. For security-sensitive behavior, follow [`SECURITY.md`](SECURITY.md) instead of opening a public issue.
