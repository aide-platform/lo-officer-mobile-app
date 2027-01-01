# file_picker 10.3.10, changed for the LO app

Source: https://pub.dev/packages/file_picker/versions/10.3.10 (licence: `LICENSE`).

Only `android/.../FileUtils.kt` differs from the published package (VAPT CWE-22):

- The file name sent by the other app is reduced to its last part before it is used in a path, and
  a path outside the cache folder is refused.
- Folder selection is removed, with the code that turned a folder address into a file path. The LO
  app only picks files.

The `example` and `test` folders are left out. `pubspec.yaml` of the app selects this copy with `dependency_overrides`.
