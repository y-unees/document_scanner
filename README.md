# ScanFlow

**An offline document scanner for Android.** Scan paper documents into clean PDFs, read English and Nepali text, scan QR codes and remove photo backgrounds, all on your phone with no account and no internet connection.

ScanFlow is built with Flutter and runs on Android 7.0 (API 24) and later.

## Features

**Scanning**
- Multi-page camera scanning with manual or automatic capture
- Gallery import of JPEG, PNG and WebP photos
- Automatic document edge detection with a live outline
- Eight-handle perspective crop with magnifier and rotation

**Editing**
- Nine document filters, including Black and White, Shadow Reduction, Clean Paper, Ink Boost and Whiteboard
- Zoom, pan, swipe between pages and drag to reorder
- Smart Eraser for small marks on blank paper
- Photo enhancement with JPEG or PNG export

**Saving and sharing**
- PDF export with A4, Letter or original page size, orientation, margins and three quality levels
- Searchable PDFs (English text layer)
- Local document library with search, sorting, sharing, Save a copy and printing
- Unfinished scans are saved automatically and can be resumed

**Tools**
- Offline text recognition for English, Nepali, or both, with UTF-8 text export
- Offline QR Scanner for camera and gallery, with Wi-Fi, link and payment results
- Offline background removal with brush refinement, transparent PNG export and backdrop replacement

**Also**
- Built-in offline Help Center
- Monochrome light and dark themes

## Privacy

- The release app requests only the Camera permission. It has no Internet permission. Images, documents, text recognition, QR decoding and background removal never leave the device.
- There are no accounts, analytics or ads.
- Documents are stored in the app's private storage. Uninstalling ScanFlow deletes them, so use **Save a copy** for anything you want to keep.
- QR results are not stored.

## Download

Release-signed APKs are published on the [Releases](../../releases) page. Since 2.0.1, each release has one APK per processor type, and the arm64 download is **81.5% smaller** than the single 142.5 MiB APK of 2.0.0.

**Most modern Android phones should download the arm64 APK.**

| APK | For | Size (2.0.1) |
| --- | --- | --- |
| `scanflow-<version>-arm64.apk` | Almost all phones from the last several years (64-bit ARM). **Start here.** | 26.3 MiB |
| `scanflow-<version>-armv7.apk` | Phones that can't run 64-bit apps, usually older or low-cost models | 25.1 MiB |

If Android says the arm64 APK isn't compatible with your phone, use the armv7 APK instead. The armv7 APK passed the same package and signature checks, but it has not been tested on a 32-bit device. Download the APK on your phone and open it to install. You may need to allow installs from your browser or file manager. Check the APK's SHA-256 against the `SHA256SUMS` file in the release.

Each APK installs over the official 2.0.0 and earlier official releases, keeping your documents and settings.

Official APKs are signed with this certificate (SHA-256):

```
7F:A9:B0:6B:A3:85:34:70:BD:39:A5:49:A4:17:CD:73:09:B9:37:15:21:59:FA:B1:0B:13:A1:E1:0F:51:D3:65
```

You can check it with `apksigner verify --print-certs scanflow-<version>-arm64.apk`. Android won't install an official APK over a copy you built yourself, because they're signed with different keys. Use **Save a copy** to keep your documents, then uninstall your own build first.

## Build from source

Requirements:
- Flutter 3.41.x (stable) with Dart 3.11
- Android SDK (API 36 platform and build tools) and JDK 17. Android Studio provides both.
- The Android NDK and CMake, which a plugin dependency uses to build its native library. Install them with the Android Studio SDK Manager.

```sh
git clone https://github.com/y-unees/document_scanner.git
cd document_scanner
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk` and includes the arm64, armv7 and x86_64 (emulator) libraries. Release builds are signed with the key described in `android/key.properties` when that file exists (it is git-ignored). Otherwise they use your local debug key, which is fine for personal installs.

`tool/build_release.ps1` builds the official per-processor APKs into `dist/public/` and writes `SHA256SUMS`. It requires `android/key.properties`.

Run on a connected phone with USB debugging enabled:

```sh
flutter devices
flutter run -d <device-id>
```

## Project structure

```
lib/
  core/        shared models, image processing isolates, file and workspace helpers
  features/    one folder per workflow (scanner, document_editor, pdf_export,
               document_library, ocr, qr, remove_background, help, settings, ...)
android/       Android host app, Kotlin platform channels (PDF, OCR, QR, segmentation)
test/          unit and widget tests
tool/          developer benchmarks and the release build script
docs/          architecture, decisions, model provenance, testing
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for details.

## Limitations

- **Document detection is imperfect.** It needs four visible edges. Glare, curled paper, low contrast or cut-off corners may need a manual crop.
- **Nepali searchable PDFs are not supported.** The searchable text layer is English (Latin) only. Nepali OCR and UTF-8 text export work through Extract Text.
- **Password-protected PDFs** saved by earlier versions are kept unchanged, but must be opened in an external PDF reader that supports passwords. ScanFlow no longer creates protected PDFs.
- Smart Eraser is meant for small marks on plain, evenly lit paper.
- **Recovery after Android closes the app in the background.** Saved drafts reopen intact, which was checked on a phone. If Android closes the app while the camera or photo picker is open, recovering the pages from that session is covered by automated tests only.
- Opening password-protected PDFs saved by earlier versions is covered by automated tests only, because ScanFlow can no longer create such files.
- Android is the only supported platform.
- The background-removal model's training data has its own terms. See [docs/MODELS.md](docs/MODELS.md).

## Contributing

Bug reports and pull requests are welcome. Please run `flutter analyze` and `flutter test` before opening a pull request. Keep new features offline and free of network access.

## License

ScanFlow is licensed under the [Apache License 2.0](LICENSE). Bundled third-party components keep their own licenses. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
