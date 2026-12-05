# Releasing ScanFlow

## Versioning

Set `version:` in `pubspec.yaml` (`<semver>+<versionCode>`) and the `appVersion` constant shown in Settings, and add a `CHANGELOG.md` entry. Always increase the build number.

## Application identity

| Property | Value |
| --- | --- |
| `applicationId` | `app.scanflow.scanflow` |
| `namespace` | `app.scanflow.scanflow` |
| minSdk / targetSdk | 24 / 36 |

Do not change the `applicationId`. Android would treat a changed id as a separate app.

## Signing

Up to and including 2.0.0-rc.2, release builds are signed with the developer machine's **debug** key (`signingConfig = signingConfigs.getByName("debug")` in `android/app/build.gradle.kts`). Android only installs an update when it is signed with the same certificate as the installed app. A build signed with a new key cannot replace a debug-signed installation, and uninstalling deletes the app's private library and drafts.

### Recommended production setup

1. **Create the release key on a trusted machine.** Do this once and keep it forever.

   ```sh
   keytool -genkeypair -v -keystore scanflow-release.jks -alias scanflow \
     -keyalg RSA -keysize 4096 -validity 10000
   ```

   Store the keystore and both passwords in a password manager, plus one offline backup. Losing the key means future updates cannot be installed over existing installations.

2. **Keep credentials out of Git.** Create `android/key.properties` (already git-ignored):

   ```properties
   storeFile=C:/path/outside/repo/scanflow-release.jks
   storePassword=...
   keyAlias=scanflow
   keyPassword=...
   ```

3. **Load the key in `android/app/build.gradle.kts` only when the file exists**, falling back to the debug key, so contributors can still build:

   ```kotlin
   import java.util.Properties

   val keyProperties = Properties().apply {
       val file = rootProject.file("key.properties")
       if (file.exists()) file.inputStream().use { load(it) }
   }

   android {
       signingConfigs {
           if (keyProperties.isNotEmpty()) create("release") {
               storeFile = file(keyProperties.getProperty("storeFile"))
               storePassword = keyProperties.getProperty("storePassword")
               keyAlias = keyProperties.getProperty("keyAlias")
               keyPassword = keyProperties.getProperty("keyPassword")
           }
       }
       buildTypes {
           release {
               signingConfig = signingConfigs.findByName("release")
                   ?: signingConfigs.getByName("debug")
           }
       }
   }
   ```

4. Build, verify the certificate, and publish its SHA-256 in the release notes:

   ```sh
   flutter build apk --release
   apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
   ```

### Moving an existing debug-signed installation to the release key

Choose one option:

- **A. Export and reinstall (simple).** In the old app, open each document and use **Save a copy** to store it outside the app. Unfinished drafts cannot be exported, so finish or save them first. Then uninstall, install the release-signed APK, and re-import any images you need. Saved PDFs remain usable from the location you chose.
- **B. Key rotation (keeps data, Android 9+).** Use APK Signature Scheme v3 key rotation. The new key is certified by the old debug key, so Android 9+ accepts the update in place:

  ```sh
  apksigner rotate --out scanflow.lineage \
    --old-signer --ks ~/.android/debug.keystore --ks-key-alias androiddebugkey \
    --new-signer --ks scanflow-release.jks --ks-key-alias scanflow
  apksigner sign --ks ~/.android/debug.keystore --ks-key-alias androiddebugkey \
    --next-signer --ks scanflow-release.jks --ks-key-alias scanflow \
    --lineage scanflow.lineage --out scanflow-signed.apk app-release-unsigned.apk
  ```

  This ties every future release to the debug keystore as well, so it must be backed up too. Android 7–8 devices still verify the old (debug) signature.

Publish only release-key builds. Option A is recommended because the only debug-signed installation is the developer's test phone.

## Publishing to GitHub

```sh
git status                      # clean working tree
git log --oneline               # review commits
git push -u origin main
git tag -a v2.0.0-rc.2 -m "ScanFlow 2.0.0-rc.2"
git push origin v2.0.0-rc.2
```

Then create a GitHub Release for the tag, mark it as a pre-release, attach `scanflow-2.0.0-rc.2.apk` and its `SHA256SUMS`, and paste the CHANGELOG entry. With the GitHub CLI:

```sh
gh release create v2.0.0-rc.2 scanflow-2.0.0-rc.2.apk SHA256SUMS \
  --prerelease --title "ScanFlow 2.0.0-rc.2" --notes-file release-notes.md
```

Never commit APKs, keystores or `key.properties`.
