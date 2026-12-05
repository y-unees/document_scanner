# Technical decisions

- Keep GoRouter, Riverpod, the Android package/signing compatibility, and the existing workspaces, filters, renderer, and document library.
- Private draft storage is separate from disposable workspace cache and the library. Flush the original bytes, then publish a new manifest by renaming a flushed staging file in the same directory. Keep the prior committed manifest and its assets. Restore into a fresh working session so draft deletion cannot invalidate a live editor or a saved document.
- Draft metadata permits the filename, paper size, quality, orientation, margins, and searchable text preference from export. Passwords and password-protection state stay outside the draft store.
- Quick Tools entries and guide topics follow working features. No inactive tools are presented as complete.
- Use the existing Android PDF preview and Dart PDF export during foundation work. Evaluate additional engines and licenses in the milestones that need them.
- Each candidate increments the Android version code. Device acceptance and external Android reader checks remain gates for stable 2.0.0.

## Background removal

- Bundled U²-NetP FP32 from the rembg `v0.0.0` weight artifact, verified against SHA-256 `309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8` (4,574,861 bytes). Model author Xuebin Qin confirmed Apache 2.0 applies to the released weights. Attribution goes to Xuebin Qin, Zichen Zhang, Chenyang Huang, Masood Dehghan, Osmar R. Zaiane, and Martin Jagersand, *U²-Net: Going Deeper with Nested U-Structure for Salient Object Detection*, Pattern Recognition 106, 107404 (2020). [Upstream weight-license confirmation](https://github.com/xuebinqin/U-2-Net/issues/208) · [Published weight artifact](https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx) · [Checksum and conversion provenance](https://huggingface.co/nfa04/u2netp-onnx)
- Pin the MIT-licensed `onnxruntime-android:1.23.2` CPU runtime. The Android artifact contains arm64, ARMv7 and x86 variants. ScanFlow reuses one session on a worker with two intra-op threads and cancels through the native run options. The full LiteRT U²-Net conversion examined was 88 MB before adding a runtime, so the smaller U²-NetP artifact was chosen for this checkpoint. The APK bundles the model license and the 1.23.2 runtime license and third-party notices. [Maven Central runtime artifact](https://central.sonatype.com/artifact/com.microsoft.onnxruntime/onnxruntime-android/1.23.2) · [LiteRT model card](https://huggingface.co/litert-community/U-2-Net/blob/main/README.md)
- Normalize EXIF and stretch the input into the model's RGB NCHW float tensor at 320 × 320. Resample the fused saliency mask over the oriented image and multiply it by the original alpha. Clear RGB under fully transparent pixels. Preview at up to 1,000 pixels on the longest edge. PNG exports preserve oriented dimensions up to 4,096 pixels on the longest edge. Inputs above 32 megapixels are rejected before full decode. [Upstream ONNX preprocessing and fused head](https://github.com/danielgatis/rembg/blob/main/rembg/sessions/u2netp.py)
- Release builds keep the ONNX Runtime Java classes that native inference resolves by name. [ONNX Runtime Android build instructions](https://onnxruntime.ai/docs/build/android.html#note-proguard-rules-for-r8-minimization-android-app-builds-to-work)
- Paint in transformed image-local coordinates on the 320 × 320 prediction grid. Move mode controls zoom and pan. Stroke history holds up to 24 edits and reset restores the original prediction. Feathering is applied before resampling. Reduced previews coalesce changes and discard outdated results.

## Offline QR Scanner

- Pin Apache-2.0 ZXing Core 3.5.4 and bundle its license. Decode the existing Flutter camera's Y plane and sampled gallery images on an Android worker. This adds no camera stack or ML recognition runtime. [ZXing release](https://github.com/zxing/zxing/releases/tag/zxing-3.5.4) · [Dependency license](https://zxing.github.io/zxing/dependency-management.html)
- Pause decoding and release the camera for a result or picker. Keep decoded data in memory for the current scan. Sensitive clipboard copies use the Android redaction flag. Only explicit actions can open another application. [Android sensitive clipboard](https://developer.android.com/develop/ui/views/touch-and-input/copy-paste)
- Request the existing Android camera permission before initializing CameraX for QR. A denied request leaves gallery import available.
- Use Android 11+ Wi-Fi Add Networks with individual result checks. Report save, existing entry, cancellation or failure. Android Wi-Fi settings provide the fallback and show actual connection state. [Android Wi-Fi Add Networks](https://developer.android.com/develop/connectivity/wifi/wifi-save-network-passpoint-config)
- Display defined UPI pay and checksummed EMV merchant fields. Preserve exact decoded text for unknown and proprietary formats. [EMV QR Code Specifications](https://www.emvco.com/emv-technologies/qr-codes/)

## Camera recovery and offline text extraction

- Raw captures and processed snapshots share a private draft identity. Numerical filenames preserve shutter order. Publication uses a flushed staging file and atomic rename. The first valid editor snapshot takes precedence and permits raw-copy cleanup.
- Use the single-threaded Tesseract4Android 4.9.0 runtime. It supports API 21+, ships on the app's Android ABIs, and uses bundled weights. Google's bundled ML Kit also supports Latin and Devanagari. Tesseract enables direct Nepali and combined Nepali–English selection with locally bundled language data and exposes word boxes and engine confidence. [Tesseract4Android](https://github.com/adaptech-cz/Tesseract4Android/tree/4.9.0) · [ML Kit Android options](https://developers.google.com/ml-kit/vision/text-recognition/v2/android)
- Bundle Apache-2.0 tessdata_fast 4.1.0. SHA-256 for English is `7d4322bd2a7749724879683fc3912cb542f19906c83bcc1a52132556427170b2` and for Nepali is `280ba9450b4f21afbf5985e0de87857b75a972577c50ef0603c141ddde4f1cb8`. Wrapper and native component notices ship under `assets/ocr`. [Language weights and license](https://github.com/tesseract-ocr/tessdata_fast/tree/4.1.0)
- Place the PDF text layer over the fitted image using its actual render size, with PDF coordinates measured from the bottom edge. English export uses the standard PDF Helvetica face and Latin-1. Devanagari shaping and extraction are outside that text layer. The offline OCR workflow retains Nepali Unicode.
- qpdf 12.4.2 was integrated for AES-256 protection in rc.1. From rc.2 ScanFlow no longer creates or changes PDF protection. The unchanged native bridge is kept only to detect PDFs that need a password, so files protected by earlier versions can be identified and handed to an external reader.

### Rebuilding the qpdf bridge

Run `tool/build_pdf_native.ps1 -Inputs <archive-directory> -Abi <abi>` from PowerShell for `arm64-v8a`, `armeabi-v7a`, and `x86_64`. Supply the verified archives below. The script checks their SHA-256 values, builds with Android SDK CMake 3.22.1 and NDK 28.2, and writes the libraries used by Gradle.

- `qpdf-12.4.2.tar.gz`. [Pinned GitHub source archive](https://github.com/qpdf/qpdf/archive/refs/tags/v12.4.2.tar.gz)
- `tess-4.9.0.aar`. [Pinned Android runtime archive](https://jitpack.io/cz/adaptech/tesseract4android/tesseract4android/4.9.0/tesseract4android-4.9.0.aar)
- `jpegsrc.v9f.tar.gz`. [IJG v9f source archive](https://www.ijg.org/files/jpegsrc.v9f.tar.gz)

## 2.0 final scope (rc.2)

- Image Tools, Protect PDF and password protection in PDF export were removed to reduce scope and maintenance. PDF Toolkit, QR generation and an ID-card layout are deferred. No placeholder tools are shown.
- Existing encrypted PDFs are never modified, decrypted or deleted. The library detects them (native qpdf inspection with an empty password, falling back to a trailer or cross-reference `/Encrypt` check), skips the in-app preview and print, and keeps Share, Save a copy, Rename and Delete. An in-app password viewer was rejected because it would write decrypted copies to disk.
- The prebuilt `libscanflow_pdf.so` libraries are kept unchanged to avoid an NDK rebuild late in the release.
- The document-detection photographs are kept out of the public repository because their redistribution rights are unknown. Public coverage uses synthetic images generated in tests.
