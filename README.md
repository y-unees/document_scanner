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

Signed APKs are published on the [Releases](../../releases) page. Download the latest `scanflow-<version>.apk` on your phone and open it to install. You may need to allow installs from your browser or file manager.

## Build from source

Requirements:
- Flutter 3.41.x (stable) with Dart 3.11
- Android SDK (API 36 platform and build tools) and JDK 17. Android Studio provides both.
- The NDK is **not** required. The PDF bridge library is prebuilt in `android/app/src/main/jniLibs/`.

```sh
git clone https://github.com/y-unees/document_scanner.git
cd document_scanner
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. Without a release keystore, the build is signed with your local debug key, which is fine for personal installs. To sign a distributable build, see [docs/RELEASING.md](docs/RELEASING.md).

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
tool/          developer benchmarks and the native PDF library build script
docs/          architecture, decisions, testing, release process and history
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for details.

## Limitations

- Edge detection needs four visible edges. Glare, curled paper, low contrast or cut-off corners may need a manual crop.
- Searchable PDFs support English (Latin) text only. For Nepali, use Extract Text and save a UTF-8 text file.
- Smart Eraser is meant for small marks on plain, evenly lit paper.
- ScanFlow does not create password-protected PDFs. Protected PDFs saved by earlier versions are kept, but must be opened in an external PDF reader.
- Android is the only supported platform.

## Contributing

Bug reports and pull requests are welcome. Please run `flutter analyze` and `flutter test` before opening a pull request. Keep new features offline and free of network access.

## License

ScanFlow is licensed under the [Apache License 2.0](LICENSE). Bundled third-party components keep their own licenses. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
