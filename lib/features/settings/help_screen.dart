import 'package:flutter/material.dart';

import '../../core/ui.dart';

typedef _Guide = (
  String title,
  String description,
  List<String> steps,
  String tip,
);

const _topics = <String, List<_Guide>>{
  'Capture and import': [
    (
      'Get started',
      'Choose how to bring pages into a scan.',
      [
        'Tap Scan Document or the floating camera button to use the camera.',
        'Use Import Images on Home for photos from the gallery.',
        'Review crops, edit the pages, then choose Export PDF.',
      ],
      'ScanFlow processes your images on the device.',
    ),
    (
      'Scan one or several pages',
      'Use manual or automatic capture.',
      [
        'Hold the camera over the whole page and leave space around its corners.',
        'Tap the shutter in Manual mode. In Auto mode, hold still while the outline stabilizes.',
        'Move away from the page before framing the next one. Tap Done when you have all the pages.',
      ],
      'Automatic capture depends on the camera and lighting. The shutter remains available in Manual mode.',
    ),
    (
      'Import images',
      'Bring one or several existing photos into the editor.',
      [
        'On Home, tap Import Images and select photos.',
        'Review and apply each crop. Use Add pages to bring in more images later.',
      ],
      'Cancel the picker to go back to the screen you came from.',
    ),
    (
      'Review detection and adjust the crop',
      'Check the outline and adjust all eight handles.',
      [
        'Start with the suggested crop. Use Auto Detect to try the outline again.',
        'Drag one of the four corners to move just that corner. Drag an edge midpoint to move the corresponding edge.',
        'Use Rotate right if needed. Check the perspective preview and tap Apply crop.',
      ],
      'Glare, curved paper and missing corners can require a manual crop or a retake.',
    ),
  ],
  'Edit images': [
    (
      'Zoom, pan and turn pages',
      'Inspect fine details while keeping your current crop.',
      [
        'Pinch or double-tap the preview to zoom. Drag the zoomed image to pan.',
        'Return to the default zoom to swipe between pages. Tap a thumbnail to jump directly.',
        'Hold and drag a page thumbnail to reorder the document.',
      ],
      'Zoom affects the preview only. Use Crop to change the exported page boundaries.',
    ),
    (
      'Choose a document filter',
      'Select the appearance of a scanned page.',
      [
        'Swipe the filter row and tap a preview to apply it to the current page.',
        'Try Clean Paper for uneven paper, Ink Boost for faint strokes, or Whiteboard for colored markers.',
        'Use the apply-to-all icon if the same filter suits every page.',
      ],
      'Use Original when you need to preserve the source colors closely.',
    ),
    (
      'Use Smart Eraser safely',
      'Remove a small blemish from a blank area.',
      [
        'Open the page actions menu and choose Smart Eraser.',
        'Brush over the blemish. Erase mask subtracts from the selection.',
        'Tap Preview cleanup and compare Before and After. Apply only after checking the result.',
      ],
      'Retake the photo if something covers writing, a signature, or a stamp.',
    ),
    (
      'Enhance a photo',
      'Adjust an image and save a separate copy.',
      [
        'Tap Enhance Photo and choose an image.',
        'Select an adjustment and move its slider. Hold the preview to compare with the original.',
        'Export as JPEG or PNG. Choose PNG to keep transparency.',
      ],
      'Use Undo or Reset when an adjustment goes too far.',
    ),
  ],
  'Save and recover': [
    (
      'Export a PDF',
      'Preview the document before saving it.',
      [
        'In the editor, choose Export PDF.',
        'Set the filename, page size, orientation, margins and quality.',
        'Tap Preview PDF and check the pages. Save to Documents when ready.',
      ],
      'Compact quality is useful for sharing. High quality retains more image detail.',
    ),
    (
      'Recover an unfinished scan',
      'Continue a scan from the last saved draft.',
      [
        'On Home, find Continue Unfinished Scan.',
        'Tap Captured pages to review photos taken before Done. Tap another draft to reopen its saved edits.',
        'Save the finished PDF in Documents, or use Delete draft to discard the unfinished scan.',
      ],
      'Camera pages are saved individually as you capture them. Review the latest edits after an interruption.',
    ),
    (
      'Manage and share saved files',
      'Find earlier scans and enhanced photos in Documents.',
      [
        'Open Documents, then search or change the sort order.',
        'Open a file or use its menu to share or save a copy.',
        'Use Save a copy to keep a file outside the app.',
      ],
      'Removing the app also removes its private library.',
    ),
  ],
  'Troubleshooting': [
    (
      'Camera access, glare and slow previews',
      'Check the most common scanning problems.',
      [
        'If the camera is unavailable, check its Android permission or use Import Images.',
        'For glare or a weak outline, change the light or angle and straighten the page.',
        'Give large pages time to finish processing. If needed, reduce the PDF export quality.',
      ],
      'Changing PDF quality affects the output size. The original image is preserved.',
    ),
  ],
  'Remove BG': [
    (
      'Remove a photo background',
      'Isolate a subject on your device.',
      [
        'Open Remove BG and tap Choose image. ScanFlow processes the photo automatically.',
        'Tap the comparison icon to show the original or the cutout.',
        'Select Backdrop and tap Transparent. Tap Export image to save the transparent PNG.',
      ],
      'The checkerboard represents transparency. Your original photo is preserved.',
    ),
    (
      'Refine edges with Restore and Remove',
      'Paint on the mask to correct the automated cutout.',
      [
        'With the cutout visible, use Move to zoom and pan. Select Restore or Remove to paint.',
        'Adjust Brush size. Restore brings back original pixels and Remove hides them.',
        'Use the Undo and Redo icons, or choose Reset mask under Image options. Select Refine for edge feathering.',
      ],
      'Each finished stroke updates the preview. Export image applies your current edits.',
    ),
    (
      'Replace or blur a background',
      'Preview and export a new backdrop behind the cutout.',
      [
        'With the cutout visible, select Backdrop and pick Solid color, Custom image, or Blur original background.',
        'Use Transparent to return to a checkerboard preview.',
      ],
      'An image replacement is cropped to fill the original photo shape.',
    ),
  ],
  'QR Scanner': [
    (
      'Scan a QR code with the camera or gallery',
      'Read printed codes and screenshots offline.',
      [
        'On Home, open QR Scanner under Quick Tools. Align the code with the frame.',
        'Use the flashlight in low light, or tap Scan from gallery to open a photo or screenshot.',
        'Dismiss the result or tap the Scan again icon beside the heading. Point away from the previous code before scanning it again.',
      ],
      'Gallery scanning remains available when camera permission is off.',
    ),
    (
      'View, copy or connect to a Wi-Fi network',
      'Review the credentials before using Android to add a network.',
      [
        'Check the network name and security. Use the eye icon to reveal the password and the copy icon beside it to copy.',
        'Tap Connect to Wi-Fi and review the Android confirmation. Cancel to leave the network unchanged.',
        'If Android cannot add it automatically, open Wi-Fi settings and enter the credentials manually.',
      ],
      'A saved network is not proof of an active connection. Check its status in Android settings.',
    ),
    (
      'Read payment and other QR results safely',
      'Review the decoded information and decide whether to act on it.',
      [
        'Check the full address before confirming a website or the recipient before using a payment app.',
        'Use Result options to show the exact QR content. Unrecognized results show it directly.',
        'Copy, share, or open the suggested app only when you trust the source.',
      ],
      'QR decoding stays on the device. ScanFlow keeps no QR history and does not send payments.',
    ),
  ],
  'Text extraction': [
    (
      'Recognize English or Nepali text',
      'Read text in photos and scanned pages offline.',
      [
        'Open Extract Text in Quick Tools and choose images, or tap the text icon in the document editor.',
        'Choose English, Nepali, or Nepali + English. Tap Recognize text.',
        'Review the editable result. Copy, share, or save it as a UTF-8 text file.',
      ],
      'Use a sharp, upright image. Review names, numbers, and Devanagari marks before sharing.',
    ),
    (
      'Export a searchable PDF',
      'Add an English search layer over the scanned pages.',
      [
        'In Export PDF, enable Searchable text and tap Preview PDF.',
        'Wait for each page to be read. Cancel recognition to return to export settings.',
        'If recognition fails, retry or choose Export image-only PDF.',
      ],
      'For Nepali text, use Extract Text and save the UTF-8 text file.',
    ),
  ],
  'Image Tools': [
    (
      'Compress, resize or convert images',
      'Create new copies and compare their actual sizes.',
      [
        'Open Image Tools in Quick Tools and choose one or more images.',
        'Choose a tool and an output format. Set quality for compression, or choose dimensions or a percentage for resizing.',
        'Tap Process images. Review the measured sizes and dimensions. Save the selected image or share the results.',
      ],
      'JPEG fills transparent areas with white. Choose PNG or WebP to keep alpha.',
    ),
    (
      'Remove photo metadata',
      'Export a copy without camera and location information.',
      [
        'Choose Remove metadata and an output format.',
        'Process the images and save the new copies.',
      ],
      'The new copies retain the image orientation.',
    ),
  ],
  'PDF protection': [
    (
      'Protect a PDF with a password',
      'Save a new AES-256 protected PDF.',
      [
        'In Export PDF, turn on Password protection and confirm the password. It can be combined with Searchable text.',
        'To protect an existing file, open Protect PDF in Quick Tools and select it.',
        'Use the owner password to remove or change existing protection. Save the new copy in a location you choose.',
      ],
      'Keep the password and the original file. Changing protection can invalidate signatures in the new copy.',
    ),
  ],
};

class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key});

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    bool matches(_Guide guide) => _query
        .split(RegExp(r'\s+'))
        .every(
          (word) => [
            guide.$1,
            guide.$2,
            ...guide.$3,
            guide.$4,
          ].join(' ').toLowerCase().contains(word),
        );
    final categories = {
      for (final entry in _topics.entries)
        entry.key: entry.value.where(matches).toList(),
    }..removeWhere((_, guides) => guides.isEmpty);
    return Scaffold(
      appBar: AppBar(title: const Text('Help & User Guide')),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            TextField(
              decoration: const InputDecoration(
                labelText: 'Search tutorials',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
            if (categories.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('No tutorials match your search.'),
              ),
            for (final category in categories.entries) ...[
              const SizedBox(height: 24),
              Text(category.key, style: theme.textTheme.titleMedium),
              for (final guide in category.value)
                ExpansionTile(
                  key: PageStorageKey(guide.$1),
                  tilePadding: EdgeInsets.zero,
                  title: Text(guide.$1),
                  subtitle: Text(guide.$2),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (index, step) in guide.$3.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text('${index + 1}. $step'),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(guide.$4, style: theme.textTheme.bodySmall),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}
