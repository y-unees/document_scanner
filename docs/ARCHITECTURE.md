# Architecture

ScanFlow is a single Flutter application targeting Android. All processing happens on the device.

## Layers

| Path | Responsibility |
| --- | --- |
| `lib/main.dart` | App entry, `ProviderScope`, GoRouter configuration, the bottom navigation shell with the docked Scan button, and image-picker result recovery after Android process death. |
| `lib/core/` | Shared models (`models.dart`), the image-processing isolate and preview worker (`image_processing.dart` and its `part` files: filters, cutout, preview worker), document cleanup, workspace (disposable cache) management, media and platform-file helpers, sharing, and common UI widgets. |
| `lib/features/<feature>/` | One folder per workflow: `scanner` (camera, detection, crop), `document_editor` (editor, drafts, Smart Eraser), `pdf_export`, `document_library`, `image_enhancer`, `ocr`, `qr`, `remove_background`, `pdf_protection` (read-only detection of legacy encrypted PDFs), `help`, `settings`, `home`. |
| `android/app/src/main/kotlin/` | Platform channels: PDF page rendering and Save a copy (`MainActivity.kt`), password-protected PDF detection via qpdf (`PdfTools.kt`), Tesseract OCR (`OcrTools.kt`), ZXing QR decoding (`QrTools.kt`), and U²-NetP background segmentation via ONNX Runtime (`SubjectSegmentation.kt`). |
| `android/app/src/main/cpp/` | JNI bridge to qpdf. Prebuilt as `jniLibs/*/libscanflow_pdf.so` by `tool/build_pdf_native.ps1`. |

## State and navigation

- **Riverpod** holds preferences, the document library, drafts and the document-launch coordinator.
- **GoRouter** defines the routes. Home, Documents, Remove BG and Settings live inside the navigation shell. Camera, crop, editor, export, file view, OCR, QR, Enhance Photo and Help are full-screen routes above it. Unknown locations open Home.

## Storage

| Location | Contents | Lifetime |
| --- | --- | --- |
| App cache: workspaces | Working copies, previews and temporary exports | Cleared after one day of inactivity, or from Settings |
| Private app storage: `scan-drafts` | Camera captures and editor drafts, written atomically (flushed staging file, then rename) | Until saved or discarded |
| Private app storage: `library` | Saved PDFs and images, each with JSON metadata | Until the user deletes it or uninstalls the app |
| SharedPreferences | Theme, default filter, PDF quality and paper, photo format | Persistent |

Files leave the app only through explicit user actions: Share (Android share sheet), Save a copy (Storage Access Framework), or Print.

## Processing

- Detection, rectification, filters and previews run in Dart isolates, so the UI thread stays responsive. Source images are never modified, and exports strip EXIF and text metadata.
- PDFs are written with `package:pdf`. Searchable PDFs add an invisible Latin-1 text layer from English OCR.
- Android's `PdfRenderer` provides bounded-resolution previews. It cannot open password-protected PDFs, so the library detects them first and offers Share or Save a copy instead.

See [DECISIONS.md](DECISIONS.md) for the reasoning behind the main technical choices.
