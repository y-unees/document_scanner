# Testing

## Automated tests

```sh
flutter analyze
flutter test
```

The suite in `test/` contains unit and widget tests for detection geometry, crop handles, filters, the editor, drafts and recovery, navigation, PDF export and searchable text, OCR, QR payload parsing, background cutout, protected-PDF detection and the Help Center. The tests run on the host without a device. Platform channels are mocked where needed.

## Known testing issue

On Windows, `Home recovers captured pages into crop review and confirms draft deletion` in `test/document_navigation_test.dart` fails intermittently, in about 3 of 10 runs. It fails at the same rate on 2.0.0, so 2.0.1 did not introduce it. The cause is a file-lock timing race in the test's host file I/O, not in the app. Android users are not affected. The failure is not hidden or skipped: if it fails, rerun the test on its own to confirm. The recovery flow itself was checked on a physical device for 2.0.0.

## Private detection fixtures (optional)

`test/document_detection_fixture_test.dart` measures detection accuracy against annotated real-world photographs. Those photographs are **not** part of the public repository, because their redistribution rights could not be established. Only the annotation files (`reference.json`, `baseline_1_1.json`) are tracked.

- Without the photographs, the test is **skipped** with an explanatory reason. The public suite still covers detection through synthetic images generated inside `test/` (see `document_detection_synthetic_test.dart`).
- To run it locally, place the JPEG and WebP files named in `test/fixtures/document_detection/reference.json` in that folder (they are git-ignored), then run:

```sh
flutter test test/document_detection_fixture_test.dart
```

Optional diagnostics:

```sh
flutter test --dart-define=SCANFLOW_BENCHMARK_PREVIEW=true --dart-define=SCANFLOW_DIAGNOSTIC_IMAGES=true test/document_detection_fixture_test.dart
```

Results are written to `.dart_tool/detection-qa/`.

## Developer tools

`tool/` contains an editor benchmark (`flutter test tool/benchmark_editor_test.dart`) and Python evaluation scripts used during detection and cleanup research. They also need the private fixtures and are not part of the regular suite.

## Device checks before a release

Use synthetic documents and QR codes only.

1. Install the arm64 APK over the previous official release (`adb install -r`) and confirm that Documents, drafts and Settings are preserved.
2. Scan two pages with the camera, crop, apply a filter, export a PDF and a searchable PDF, then reopen them from Documents.
3. Open a previously saved password-protected PDF and a damaged PDF. Check the notices, that Print is hidden, and Share and Save a copy.
4. Remove a background, switch tabs and return, then export a transparent PNG.
5. Scan a synthetic QR code from the camera and from the gallery.
6. Recognize English and Nepali text from a synthetic page.
7. Open the Help Center from Home and from Settings in light and dark themes.
