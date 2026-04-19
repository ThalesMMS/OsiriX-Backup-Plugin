# Security Policy

## Reporting Security Issues

Do not report security vulnerabilities through public GitHub Issues.

Use GitHub private vulnerability reporting from this repository's **Security** tab by selecting **Report a vulnerability**.

If that private reporting path is unavailable, contact a maintainer privately through GitHub and ask for a secure reporting channel before sending technical details.

## Scope

Security reports are especially relevant when they involve:

- Backup or transfer logic that could send DICOM studies to the wrong destination
- Credential, token, certificate, or authentication handling
- PACS access control, AE title handling, or DCMTK command invocation
- Integrity validation, deduplication, manifest generation, or report output
- Logging or error handling that could expose PHI or sensitive environment details
- Any path that could lead to unauthorized PACS access, PHI exposure, data corruption, or silent backup failure

## What to Include

Provide enough information for maintainers to understand and reproduce the issue safely:

- A short description of the vulnerability and expected impact
- Affected plugin version, commit, or branch
- macOS and OsiriX versions when relevant
- Sanitized reproduction steps
- Sanitized logs or command output, if needed
- Whether the issue requires local access, plugin configuration access, network access, or a malicious PACS/storage destination

Maintenance triage is best-effort. Expect an acknowledgment within 7 days for reports submitted through the private channel.

## Data Safety

Never include actual PHI, patient identifiers, real DICOM metadata, credentials, private keys, production PACS hostnames, production AE titles, screenshots containing patient data, or unsanitized `~/Library/Logs/OsiriXBackup.log` excerpts in a vulnerability report.

Use synthetic data, anonymized fixtures, and redacted logs. If sensitive artifacts appear necessary to demonstrate a vulnerability, state that in the private report and wait for maintainer guidance before transmitting them.

## Public Disclosure

Please give maintainers time to investigate and prepare a fix before public disclosure. Public issues or pull requests that contain sensitive security details may be edited, hidden, or closed to reduce exposure.
