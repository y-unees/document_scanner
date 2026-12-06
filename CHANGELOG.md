# Changelog

All notable changes to ScanFlow are recorded here. Versions follow [Semantic Versioning](https://semver.org/).

## [2.0.1] — 2026-12-06

A maintenance release with much smaller downloads. Features are unchanged.

### Changed
- Releases now provide one APK per processor type, with compressed native libraries:
  - `arm64` for almost all current phones: 26.3 MiB, down from 142.5 MiB (−81.5%).
  - `armv7` for phones that can't run 64-bit apps: 25.1 MiB (−82.4%).
- The installed app is larger than the download, because Android unpacks the native libraries during installation.
- Password-protected PDFs saved by earlier versions are now detected with Android's built-in PDF renderer. PDFs that can't be checked, such as damaged files, also skip the preview and Print, and keep Share, Save a copy, Rename and Delete.

### Removed
- The remaining Protect PDF components, including the qpdf library. ScanFlow no longer contains any PDF encryption code.
- x86_64 (emulator) libraries from the published APKs.

### Upgrading
- Both APKs install over the official 2.0.0, keeping documents, drafts and settings. They are signed with the same certificate.

### Testing
- The arm64 APK was installed over the official 2.0.0 on a physical Android 13 phone. Documents, drafts and settings were preserved. Camera scanning, live QR scanning, searchable PDF export and background removal passed.
- The armv7 APK passed package, ABI and signature checks, but has not been tested on a 32-bit device.
- Known testing issue: one recovery widget test fails intermittently on Windows hosts. It is not caused by this release and does not affect Android users. See `docs/TESTING.md`.

## [2.0.0] — 2026-12-06

First stable release of ScanFlow 2.0. The app is the same as 2.0.0-rc.2; only the version number changed.

- The first release-signed APK. See the README for the signing certificate fingerprint.
- Checked on a physical Android 13 phone: upgrade from rc.1 keeps documents, image import with automatic edge detection, offline OCR, searchable PDF export (text layer confirmed in two external PDF readers), reopening from the library after a restart, and draft recovery after the app is force-closed.

### Known limitations
- Nepali searchable PDF text layers are not supported. Use Extract Text for Nepali.
- Existing password-protected PDFs must be opened in an external compatible reader.
- Document detection is imperfect and may need a manual crop.
- If Android closes the app while the camera or photo picker is open, recovering the pages from that session is covered by automated tests only.
- An official APK can't be installed over a self-built or pre-release copy, because they're signed with different keys.

## [2.0.0-rc.2] — 2026-12-05

Final release candidate for ScanFlow 2.0.0. It focuses on a smaller, more reliable app.

### Added
- New offline **Help Center** with a Quick Start card, topic tiles, step-by-step guides, troubleshooting, and a privacy and offline section. Search covers titles, topics, descriptions and keywords. Open it from Home (**?**) or Settings.
- Password-protected PDFs saved by earlier versions are detected. ScanFlow shows a clear notice and keeps **Share**, **Save a copy**, **Rename** and **Delete** available, so the file can be opened in an external PDF reader.

### Changed
- Remove BG keeps your current image, cutout, mask edits and backdrop while you switch between tabs. Choosing a new image asks before discarding edits.
- Home Quick Tools now lists QR Scanner and Extract Text.
- Unknown or retired links open Home.

### Removed
- **Image Tools** (compress, resize, convert, remove metadata).
- **Protect PDF** and the **Password protection** option in PDF export. ScanFlow no longer creates encrypted PDFs. Existing encrypted files are kept unchanged.

### Fixed
- Tapping the bottom of a list (for example **Help & User Guide** in Settings) could open the camera through the floating Scan button.
- Opening an encrypted PDF showed a raw platform error.
- Help advised lowering PDF quality to speed up editor previews, which has no effect.

### Known limitations
- Release candidate, not yet verified as stable.
- Nepali searchable PDF text layers are not supported. Use Extract Text for Nepali.
- Existing password-protected PDFs must be opened in an external compatible reader.
- Document detection is imperfect and may need a manual crop.
- Process-death recovery is not fully verified on physical devices. Some rc.2 behaviour was verified by automated tests only.

## [2.0.0-rc.1] — 2026-11-26

### Added
- Offline background removal (U²-NetP) with Restore/Remove brushes, transparent PNG export and backdrop replacement.
- Offline QR Scanner (camera and gallery) with Wi-Fi, link and payment result handling.
- Offline English and Nepali OCR with UTF-8 text export, and English searchable PDFs.
- Durable drafts: camera pages are saved as they are captured, and unfinished scans can be resumed from Home.
- Searchable in-app user guide.

## [1.5.x] — 2026-11

- Five-position bottom navigation with a centred floating Scan button.
- Clean Paper, Ink Boost and Whiteboard filters with a thumbnail carousel.
- Camera and gallery cancellation return to the originating screen.

## [1.4.0]

- Pinch and double-tap zoom, panning and page swipes in the editor.
- Reusable preview worker with bounded caches.
- Smart Eraser for small marks on blank paper.

## [1.3.0] and earlier

- Multi-page camera scanning with live outline and automatic capture, gallery import, eight-handle perspective crop with magnifier and rotation, photo enhancement, PDF export, local document library, sharing and printing, light and dark themes.

