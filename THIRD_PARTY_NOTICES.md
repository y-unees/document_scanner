# Third-party notices

ScanFlow's original source code is licensed under the [Apache License 2.0](LICENSE). That license does **not** change the license of any third-party component listed below. Each component remains under its own terms, and the Android application ships the corresponding license texts in `android/app/src/main/assets/`.

## Bundled native libraries, models and data

| Component | Version | License | Where it is used | License text shipped in the APK |
| --- | --- | --- | --- | --- |
| [U²-NetP](https://github.com/xuebinqin/U-2-Net) model weights (FP32 ONNX, SHA-256 `309c8469…4ddd8`) | rembg v0.0.0 artifact | Apache-2.0 ([author's confirmation](https://github.com/xuebinqin/U-2-Net/issues/208)) | Remove BG | `assets/segmentation/U2NET-LICENSE.txt` |
| [ONNX Runtime Android](https://github.com/microsoft/onnxruntime/releases/tag/v1.23.2) | 1.23.2 | MIT, plus bundled third-party notices | Remove BG inference | `assets/segmentation/ONNXRUNTIME-LICENSE.txt`, `ONNXRUNTIME-NOTICES.txt` |
| [ZXing Core](https://github.com/zxing/zxing/releases/tag/zxing-3.5.4) | 3.5.4 | Apache-2.0 | QR Scanner | `assets/ZXING-LICENSE.txt` |
| [Tesseract4Android](https://github.com/adaptech-cz/Tesseract4Android/tree/4.9.0) | 4.9.0 | Apache-2.0 | OCR wrapper | `assets/ocr/TESSERACT4ANDROID-LICENSE.txt` |
| [Tesseract OCR](https://github.com/tesseract-ocr/tesseract/tree/5.5.1) | 5.5.1 | Apache-2.0 | OCR engine | `assets/ocr/TESSERACT-LICENSE.txt` |
| [tessdata_fast](https://github.com/tesseract-ocr/tessdata_fast/tree/4.1.0) `eng`, `nep` | 4.1.0 | Apache-2.0 | OCR language data | `assets/ocr/TESSDATA-LICENSE.txt` |
| [Leptonica](https://github.com/DanBloomberg/leptonica/tree/1.85.0) | 1.85.0 | BSD-2-Clause-style | Bundled with Tesseract4Android | `assets/ocr/LEPTONICA-LICENSE.txt` |
| [libpng](https://github.com/pnggroup/libpng/tree/v1.6.48) | 1.6.48 | libpng License | Bundled with Tesseract4Android | `assets/ocr/LIBPNG-LICENSE.txt` |
| [IJG libjpeg](https://www.ijg.org/) | 9f | IJG License | Bundled with Tesseract4Android; also used by the PDF bridge | `assets/ocr/IJG-README.txt` |
| [qpdf](https://github.com/qpdf/qpdf/releases/tag/v12.4.2) | 12.4.2 | Apache-2.0 | Prebuilt `libscanflow_pdf.so` (detects password-protected PDFs) | `assets/QPDF-LICENSE.txt` |
| Android NDK libc++ runtime | NDK 28.2 | Apache-2.0 with LLVM exceptions | Statically linked into `libscanflow_pdf.so` | `assets/NDK-NOTICE.txt` |

This software is based in part on the work of the Independent JPEG Group.

Model provenance, checksums and licensing evidence (including a note on the U²-NetP training data) are in [docs/MODELS.md](docs/MODELS.md).

The prebuilt `android/app/src/main/jniLibs/*/libscanflow_pdf.so` libraries are built from `android/app/src/main/cpp/` and qpdf 12.4.2 with `tool/build_pdf_native.ps1`, which verifies the SHA-256 of every downloaded input.

## Dart and Flutter packages

Direct dependencies are declared in `pubspec.yaml` and pinned in `pubspec.lock`. All resolved packages use permissive licenses (BSD-3-Clause, MIT or Apache-2.0); none is copyleft. Flutter collects their license texts into the app, and they can be viewed in **Settings → About ScanFlow → View licenses**.

| Package | License |
| --- | --- |
| Flutter SDK and engine, `camera`, `image_picker`, `path_provider`, `shared_preferences`, `share_plus`, `go_router` | BSD-3-Clause |
| `flutter_riverpod`, `riverpod`, `image`, `archive`, `xml` | MIT |
| `pdf`, `printing`, `barcode` | Apache-2.0 |

## Android runtime libraries

The Flutter plugins and the Android host app pull these libraries into the APK. All are licensed under Apache-2.0, and the license text ships in the APK, for example in `assets/QPDF-LICENSE.txt`.

| Library | License |
| --- | --- |
| AndroidX (including CameraX, Activity, Fragment, Lifecycle, DataStore, Preference, ExifInterface, Window) | Apache-2.0 |
| Kotlin standard library and kotlinx coroutines | Apache-2.0 |
| Dagger (transitive dependency of a Google Android library) | Apache-2.0 |

## Fonts and icons

ScanFlow ships no custom fonts. The UI uses the platform's system typeface and the Material Icons subset bundled by Flutter ([Apache-2.0](https://github.com/google/material-design-icons/blob/master/LICENSE)). Searchable PDFs reference the standard PDF Helvetica font without embedding it.

## Test data

The repository contains only test images that the tests generate themselves. The document-detection photographs used during development are not distributed, because their redistribution rights could not be established. The related test skips automatically when they are absent (see `docs/TESTING.md`).
