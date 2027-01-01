# flutter_secure_storage 9.2.4, changed for the LO app

Source: https://pub.dev/packages/flutter_secure_storage/versions/9.2.4 (licence: `LICENSE`).

Only the Android code differs from the published package:

- `FlutterSecureStorage.java` always uses EncryptedSharedPreferences (AES-256-GCM, Keystore key).
- The `ciphers` folder (AES-CBC with PKCS7 padding, RSA with PKCS#1 padding) is deleted. The LO app
  always set `encryptedSharedPreferences: true`, so these classes never protected its data, but they
  were in the APK and were reported by CIRA/VAPT (CWE-649, CWE-327).
- `minSdkVersion` is 24, the lowest version with `Context.deleteSharedPreferences`.

The file name, key alias, key scheme and key prefix are unchanged, so data saved by earlier builds is still read.
`pubspec.yaml` of the app selects this copy with `dependency_overrides`.
