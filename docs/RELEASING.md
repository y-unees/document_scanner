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

`android/app/build.gradle.kts` signs release builds with the key described in `android/key.properties` **if that file exists**. Without it, release builds fall back to the local debug key. The fallback keeps contributor builds working and lets a debug-signed personal install be upgraded in place. Public releases must always be signed with the release key.

Android only installs an update signed with the same certificate as the installed app. A release-signed APK therefore cannot replace a debug-signed installation. Uninstalling deletes the app's private library and drafts (see *Moving a debug-signed installation* below).

### One-time setup (Windows PowerShell, done by the maintainer)

Type passwords only into the prompts of these tools or into your local `key.properties`. Never paste them into chats, issues or commits.

1. Create the keystore **outside the repository**:

   ```powershell
   New-Item -ItemType Directory -Force "$env:USERPROFILE\keys" | Out-Null
   keytool -genkeypair -v -keystore "$env:USERPROFILE\keys\scanflow-release.jks" `
     -alias scanflow -keyalg RSA -keysize 4096 -validity 10000 `
     -dname "CN=Unish Dhungana, O=ScanFlow"
   ```

   `keytool` prompts for the passwords. Back up the `.jks` file and both passwords in a password manager plus one offline copy. If the key is lost, future updates cannot be installed over existing installations.

2. Create `android/key.properties`. The file is git-ignored; confirm with `git check-ignore android/key.properties`.

   ```properties
   storeFile=C:/Users/<you>/keys/scanflow-release.jks
   storePassword=<keystore password>
   keyAlias=scanflow
   keyPassword=<key password>
   ```

3. Check that Gradle picks up the key. The `release` variant should report `Config: release` and a SHA-256 that differs from the debug key `A9:B1:40:3B:…:F1:10`.

   ```powershell
   cd android; .\gradlew.bat :app:signingReport; cd ..
   ```

### Building a public release APK

```powershell
flutter build apk --release
$bt = (Get-ChildItem "$env:LOCALAPPDATA\Android\Sdkuild-tools" | Sort-Object Name | Select-Object -Last 1).FullName
& "$btpksigner.bat" verify --print-certs buildpp\outputslutter-apkpp-release.apk
New-Item -ItemType Directory -Force dist\public | Out-Null
Copy-Item buildpp\outputslutter-apkpp-release.apk dist\public\scanflow-2.0.0-rc.2.apk
(Get-FileHash dist\public\scanflow-2.0.0-rc.2.apk -Algorithm SHA256).Hash.ToLower() + "  scanflow-2.0.0-rc.2.apk" |
  Set-Content -Encoding ascii dist\public\SHA256SUMS
```

Confirm that the signer is **not** `CN=Android Debug`, and put the certificate SHA-256 in the release notes. To build a debug-signed personal build again later, temporarily move `key.properties` out of `android/`.

### Moving a debug-signed installation to the release key

- **A. Export and reinstall (recommended).** In the old app, open each document and use **Save a copy** to store it outside the app. Finish or save unfinished drafts first, because they cannot be exported. Then uninstall, install the release-signed APK, and re-import images you need. Saved PDFs stay usable from the location you chose.
- **B. Key rotation (keeps data, Android 9+).** Sign with APK Signature Scheme v3 key rotation so the release key is certified by the old debug key. This permanently ties releases to the debug keystore, which must then be backed up as well.

  ```sh
  apksigner rotate --out scanflow.lineage     --old-signer --ks ~/.android/debug.keystore --ks-key-alias androiddebugkey     --new-signer --ks scanflow-release.jks --ks-key-alias scanflow
  apksigner sign --ks ~/.android/debug.keystore --ks-key-alias androiddebugkey     --next-signer --ks scanflow-release.jks --ks-key-alias scanflow     --lineage scanflow.lineage --out scanflow-rotated.apk app-release.apk
  ```

Never publish the debug-signed build.

## Publishing to GitHub

```sh
git status                      # clean working tree
git log --oneline               # review commits
git push -u origin main
git tag -a v2.0.0-rc.2 -m "ScanFlow 2.0.0-rc.2"
git push origin v2.0.0-rc.2
```

Then create a GitHub Release for the tag, mark it as a pre-release, attach the **release-signed** `scanflow-2.0.0-rc.2.apk` and its `SHA256SUMS`, and use `docs/releases/v2.0.0-rc.2.md` as the notes. With the GitHub CLI:

```sh
gh release create v2.0.0-rc.2 dist/public/scanflow-2.0.0-rc.2.apk dist/public/SHA256SUMS \
  --prerelease --title "ScanFlow 2.0.0-rc.2" --notes-file docs/releases/v2.0.0-rc.2.md
```

Never commit APKs, keystores or `key.properties`.
