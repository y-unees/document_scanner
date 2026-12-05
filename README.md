# ScanFlow

ScanFlow is an Android app for scanning documents, editing pages, enhancing photos, and exporting files on the device. It uses Flutter and Dart. The existing Python script is a reference implementation and can still be run separately.

## Set up and run

Use Flutter 3.41.9 or a compatible Flutter SDK with Dart 3.11, and install Android Studio with the Android SDK. The included package lockfile records the versions used for this build.

```sh
flutter doctor
flutter pub get
flutter devices
flutter run -d <android-device-id>
```

Enable USB debugging and accept the phone's authorization prompt to run over USB. ScanFlow supports Android API 24 and later. Android 13 uses the system photo picker for imports and the system file picker for saving copies. Camera access is requested when opening the scanner.

## Build an APK

```sh
flutter analyze
flutter test
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. For local installation, run `adb install -r build/app/outputs/flutter-apk/app-release.apk` or open the APK on the phone. The project uses Android's debug signing key for local installs. Configure a distribution key before publishing.

## Workflows

- **Scan Document** on Home and the centered **Scan** button open a multi-page camera session. Back returns to the originating tab when the session is empty. Take pages with the shutter, then tap **Done**. On supported camera streams, the viewfinder outlines a candidate while you frame it. Select **Auto** to capture after a stable lock. Move the camera away from the page between automatic captures. Each still opens in crop review with any detected corners already positioned.
- **Import Images** opens the Android photo picker. Canceling returns to Home. Select JPEG, PNG, or WebP images and review the crop for each page. Drag a corner to move one vertex, or drag an edge midpoint to move that edge. **Auto Detect** retries from the original image. Crop, Retake, and Replace are in the preview panel. Retake and Replace update the current page after crop confirmation. Rotate is in the crop workspace. Pinch or double-tap to zoom, then drag to pan. Swipe left or right at default zoom to switch pages, or tap a thumbnail. Choose a filter below the preview or use the layers icon to apply it to all pages. Long-press a thumbnail to reorder pages.
- **Document filters** include Clean Paper for uneven or tinted paper, Ink Boost for faint strokes, and Whiteboard for marker colors under uneven light. Swipe the filter carousel to reach them.
- **Smart Eraser** is in the editor’s page actions menu. Use **Brush** or **Erase mask** to mark a small spot on blank paper, and **Pan & zoom** to reposition the page. Use **Preview cleanup** to compare the result before tapping **Apply**. Cancel discards changes made since opening the workspace. To remove approved cleanup, reset the selection, preview, and apply again. Changing the crop asks whether to clear cleanup for that page.
- **Export PDF** offers visual A4, Letter, and Original selection, automatic or explicit orientation, margins, Compact/Standard/High quality, and custom filenames. Preview the finished PDF, check its actual file size, and save or share it.
- **Enhance Photo** shows a large preview and one slider for the selected adjustment. Press and hold the preview to compare with the original. Use undo, redo, individual reset, or reset all. Export JPEG or PNG. PNG preserves transparency. JPEG and scanned pages composite transparency over white.
- **Documents** offers list and grid views, thumbnails, search, sorting, context actions, and confirmed deletion of one or several files. The library offers Share, Save a copy, and Android printing. **Settings** groups appearance, scanning, export, and storage preferences.

- **Continue Unfinished Scan** appears when a camera roll or editor draft is available. Raw captures are stored before Done and reopen into crop review. A processed draft restores saved edits. Saving the PDF to Documents or explicitly discarding the draft retires it.
- **Remove BG** uses bundled U²-NetP. Preview the cutout, refine the mask with the Restore or Remove brush, and save a transparent PNG or add a backdrop.
- **QR Scanner** reads camera or gallery input offline. Wi-Fi setup and website opening require explicit user actions.
- **Extract Text** recognizes English, Nepali, or mixed text. Open it from Quick Tools or the editor. Edit, copy, share, or save UTF-8 text in page order.
- **Searchable text** in Export PDF adds an invisible English text layer. **Password protection** produces an AES-256 PDF and can be combined with searchable text. **Protect PDF** changes protection on a new copy of an existing file with the owner password.
- **Image Tools** compresses, resizes, converts, and removes metadata. The result shows actual output dimensions and byte sizes. JPEG output uses a white background for transparency.
- **Settings → Help & User Guide** offers searchable offline tutorials.

See the [release candidate report](SCANFLOW_2_0_RC.md) for verification results and the deferred Android checklist, [2.0 progress](SCANFLOW_2_0_PROGRESS.md) for milestone details, and [third-party notices](SCANFLOW_2_0_ATTRIBUTIONS.md) for model, runtime, and font details.

## Architecture and storage

`lib/features/` contains workflow screens and their domain or data code. `lib/core/` holds shared models, file lifecycle, and isolate-based image processing. GoRouter manages navigation and Riverpod manages settings and library state. Working copies and previews live in the app cache. Finished files and durable drafts use separate directories in private app storage. ScanFlow removes source EXIF and image text metadata from exports. Android's PDF renderer provides bounded-resolution page previews, and the Storage Access Framework writes copies into a user-selected location.

## Limitations

- Detection looks for four supported edges. Cropped-off corners, very low contrast, glare, curved paper, and rectangular background objects can require manual review. Crop has a corner magnifier, rotation, and a perspective preview. Live analysis is gated by supported rear-camera frame size and framing. Every device can use the shutter and still-image detection.
- Smart Eraser is intended for small defects on uniformly lit, blank paper. It may decline dark, textured, or mixed backgrounds. Retake the photograph if an object covers writing, stamps, or signatures.
- Searchable PDF uses the English recognition model and a Latin-1 text layer. Use Extract Text for Nepali UTF-8 output. Review OCR accuracy before sharing important documents.
- Android 13's in-app PDF preview requires an unencrypted input. Open saved protected PDFs in a reader that supports their password. The pre-save preview shows the document while save and share use the encrypted file.
- High quality PDF and photo export retain source resolution. Very large images or long sessions can take longer and need more memory and device storage.
- Android is the configured and tested platform. Native Save a copy and PDF rendering are implemented for Android. Gallery results recovered after Android process death open in a new document session.
- Library items are local to the installation. Save copies to keep them through an uninstall.

## Verify on an Android phone

1. Use `adb install -r build/app/outputs/flutter-apk/app-release.apk` with the phone authorized. Open ScanFlow and check that your existing Documents and Settings are present.
2. Place white paper on a reference surface, then try a pale desk, a shadow, and a receipt. Check the live boundary against the physical corners in portrait and landscape. Try **Auto** where available. Hold the same page in view and verify the page count increments once. Move away, frame the next page, and tap **Done** once the session has enough pages.
3. Photograph a sheet that extends past the frame. Confirm that the full image opens in crop review. Drag a corner and an edge midpoint, check the magnifier, then rotate and open the corrected preview. Choose a filter in the carousel and test the apply-to-all action on a two-page scan. Check that canceling Retake or Replace keeps the page.
4. Export a PDF with a filename, a forced orientation, and margins. Preview, save, reopen from Documents, and test Share, Save a copy, and Print with a configured Android printer. Test torch and camera denial in a separate session. Switch between light and dark in Settings and verify that the choice survives reopening the app.

See [the ScanFlow 1.5 report](SCANFLOW_1_5_REPORT.md) for navigation, filter timings, and verification. The [ScanFlow 1.4 report](SCANFLOW_1_4_REPORT.md) records editor and Smart Eraser results. Earlier detection and camera measurements are in [the ScanFlow 1.3 report](SCANFLOW_1_3_REPORT.md) and [the ScanFlow 1.2 report](SCANFLOW_1_2_REPORT.md).


