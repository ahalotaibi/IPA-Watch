# Release numbering

- On a new IPA Watch marketing version, set the iOS build number to 1 in
  ios/project.yml. Increase the build number only for later binaries with
  that same marketing version. The web app displays the marketing version.
- Compare the marketing version before comparing a build. Preserve third-party
  build data in catalogs, saved records, deduplication and version edit forms.
  Hide it from ordinary user-facing version labels.
- Before publishing a new version, verify the IPA metadata and test an
  in-place install from the previous public version with the same bundle ID
  and signer. Do not remove the old installation to make the check pass.
- Third-party catalogs and tools inspecting the IPA can still show its build.
