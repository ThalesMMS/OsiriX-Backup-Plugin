## Description

Describe the changes and their user-facing or operational impact.

## Related Issue

Closes #

## Testing Performed

List the checks you ran.

## Checklist

- [ ] `swift test` passes, or skipped with explanation above.
- [ ] `script/build.sh` builds and verifies the bundle without warnings if changes touch the plugin side, resources, or IsiXPluginKit usage.
- [ ] Manual IsiX DICOM Viewer validation is described above when runtime behavior changes.
- [ ] Known limitations or areas requiring maintainer validation are documented above.
- [ ] No PHI, patient identifiers, real DICOM metadata, credentials, sensitive logs, or production environment details are included in code, comments, fixtures, screenshots, or generated artifacts.
