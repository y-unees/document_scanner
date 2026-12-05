import 'package:flutter/material.dart';

/// A group of related guides shown as a tile in the Help Center.
class HelpCategory {
  const HelpCategory(this.id, this.title, this.icon, this.summary);
  final String id;
  final String title;
  final IconData icon;
  final String summary;
}

/// One short task-based guide.
class HelpArticle {
  const HelpArticle({
    required this.id,
    required this.categoryId,
    required this.title,
    required this.summary,
    required this.icon,
    required this.steps,
    required this.tip,
    this.limitation,
    this.keywords = const [],
  });

  final String id;
  final String categoryId;
  final String title;
  final String summary;
  final IconData icon;
  final List<String> steps;
  final String tip;
  final String? limitation;
  final List<String> keywords;

  HelpCategory get category => helpCategory(categoryId)!;
}

/// The category whose articles appear in the hub's Troubleshooting section.
const troubleshootingId = 'trouble';

/// The article opened by the Quick Start card.
const quickStartArticleId = 'first-scan';

const helpCategories = <HelpCategory>[
  HelpCategory(
    'scan',
    'Scan & Import',
    Icons.document_scanner_outlined,
    'Capture pages with the camera or bring in photos.',
  ),
  HelpCategory(
    'edit',
    'Edit Documents',
    Icons.tune,
    'Filters, cleanup and page order.',
  ),
  HelpCategory(
    'save',
    'Save & Share',
    Icons.folder_outlined,
    'Export PDFs and manage your files.',
  ),
  HelpCategory(
    'text',
    'Extract Text',
    Icons.text_fields,
    'Read English and Nepali text offline.',
  ),
  HelpCategory(
    'qr',
    'QR Scanner',
    Icons.qr_code_scanner,
    'Read QR codes from the camera or your photos.',
  ),
  HelpCategory(
    'bg',
    'Remove BG',
    Icons.layers_clear_outlined,
    'Cut out a subject and change its background.',
  ),
  HelpCategory(
    troubleshootingId,
    'Troubleshooting',
    Icons.help_outline,
    'Fixes for common problems.',
  ),
];

/// Categories shown as topic tiles (everything except Troubleshooting).
List<HelpCategory> get helpTopicCategories => [
  for (final category in helpCategories)
    if (category.id != troubleshootingId) category,
];

HelpCategory? helpCategory(String id) {
  for (final category in helpCategories) {
    if (category.id == id) return category;
  }
  return null;
}

HelpArticle? helpArticle(String id) {
  for (final article in helpArticles) {
    if (article.id == id) return article;
  }
  return null;
}

List<HelpArticle> helpArticlesIn(String categoryId) => [
  for (final article in helpArticles)
    if (article.categoryId == categoryId) article,
];

/// The next guide in the same category, if any.
HelpArticle? nextHelpArticle(HelpArticle article) {
  final siblings = helpArticlesIn(article.categoryId);
  final index = siblings.indexWhere((item) => item.id == article.id);
  return index >= 0 && index + 1 < siblings.length ? siblings[index + 1] : null;
}

/// Offline search. Every word of [query] must appear in an article's title,
/// summary, steps, tip, limitation, keywords or category title.
List<HelpArticle> searchHelp(String query) {
  final words = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return List.of(helpArticles);
  return [
    for (final article in helpArticles)
      if (words.every(_searchText(article).contains)) article,
  ];
}

String _searchText(HelpArticle article) => [
  article.title,
  article.summary,
  ...article.steps,
  article.tip,
  ?article.limitation,
  ...article.keywords,
  article.category.title,
].join('\n').toLowerCase();

const helpArticles = <HelpArticle>[
  // Scan & Import
  HelpArticle(
    id: quickStartArticleId,
    categoryId: 'scan',
    title: 'Scan your first document',
    summary: 'From paper to PDF in four steps.',
    icon: Icons.document_scanner_outlined,
    steps: [
      'Tap Scan Document on Home, or the camera button at the bottom.',
      'Fit the whole page in view and tap the shutter. Tap Done when you have all pages.',
      'In the editor, check each page. Tap Crop to adjust a page’s edges.',
      'Tap Export PDF, then Preview PDF, and Save to Documents.',
    ],
    tip: 'Good, even light gives the cleanest scan.',
    keywords: ['start', 'begin', 'camera', 'pdf', 'quick start'],
  ),
  HelpArticle(
    id: 'multi-page',
    categoryId: 'scan',
    title: 'Scan several pages',
    summary: 'Use manual or automatic capture.',
    icon: Icons.collections_outlined,
    steps: [
      'Hold the camera over the whole page, leaving space around the corners.',
      'In Manual mode, tap the shutter. In Auto mode, hold still while the outline settles.',
      'Move to the next page and repeat. Tap Done when finished.',
    ],
    tip:
        'If Auto mode doesn’t capture, switch to Manual. The shutter is always available there.',
    keywords: ['auto', 'manual', 'capture', 'shutter', 'pages', 'multiple'],
  ),
  HelpArticle(
    id: 'import',
    categoryId: 'scan',
    title: 'Import photos',
    summary: 'Turn existing photos into a document.',
    icon: Icons.photo_library_outlined,
    steps: [
      'On Home, tap Import Images and select one or more photos.',
      'Check each page in the editor. Tap Crop to adjust its edges.',
      'Use Add pages in the editor to bring in more later.',
    ],
    tip: 'Cancel the picker to return to where you were.',
    keywords: ['gallery', 'picture', 'existing', 'import'],
  ),
  HelpArticle(
    id: 'crop',
    categoryId: 'scan',
    title: 'Adjust the crop',
    summary: 'Fix the page outline with eight handles.',
    icon: Icons.crop,
    steps: [
      'In the editor, tap Crop. Tap Auto Detect to find the edges again.',
      'Drag a corner to move that corner, or an edge midpoint to move the whole edge.',
      'Rotate if needed, check the preview, then tap Apply crop.',
    ],
    tip:
        'Glare, curled paper or missing corners may need a manual crop or a retake.',
    keywords: [
      'corners',
      'edges',
      'handles',
      'rotate',
      'perspective',
      'outline',
      'detect',
    ],
  ),
  // Edit Documents
  HelpArticle(
    id: 'pages',
    categoryId: 'edit',
    title: 'Zoom, swipe and reorder pages',
    summary: 'Check details and arrange your document.',
    icon: Icons.zoom_in,
    steps: [
      'Pinch or double-tap to zoom, and drag to move around.',
      'Zoom back out to swipe between pages, or tap a thumbnail.',
      'Hold and drag a thumbnail to change the page order.',
    ],
    tip: 'Zoom only affects the view. Use Crop to change what is exported.',
    keywords: ['zoom', 'pan', 'reorder', 'thumbnail', 'order', 'swipe'],
  ),
  HelpArticle(
    id: 'filters',
    categoryId: 'edit',
    title: 'Choose a filter',
    summary: 'Change how a scanned page looks.',
    icon: Icons.filter_b_and_w,
    steps: [
      'Swipe the filter row and tap a preview to apply it.',
      'Try Clean Paper for uneven paper, Ink Boost for faint writing, or Whiteboard for markers.',
      'Use the apply-to-all icon to use the same filter on every page.',
    ],
    tip: 'Choose Original to keep the photo’s colours.',
    keywords: [
      'filter',
      'black and white',
      'grayscale',
      'whiteboard',
      'clean paper',
      'ink boost',
      'shadow',
      'original',
    ],
  ),
  HelpArticle(
    id: 'eraser',
    categoryId: 'edit',
    title: 'Remove a small mark',
    summary: 'Use Smart Eraser on blank areas.',
    icon: Icons.auto_fix_normal,
    steps: [
      'Open More page actions and choose Smart Eraser.',
      'Brush over the mark. Use Erase mask to undo part of the selection.',
      'Tap Preview cleanup, compare Before and After, then apply.',
    ],
    tip: 'Zoom in before brushing to mark small spots precisely.',
    limitation:
        'Smart Eraser is meant for blank paper. Retake the photo if something covers writing, a signature or a stamp.',
    keywords: ['smart eraser', 'blemish', 'spot', 'stain', 'clean', 'erase'],
  ),
  HelpArticle(
    id: 'enhance',
    categoryId: 'edit',
    title: 'Enhance a photo',
    summary: 'Adjust a photo and save a new copy.',
    icon: Icons.auto_fix_high,
    steps: [
      'On Home, tap Enhance Photo and choose an image.',
      'Pick an adjustment and move its slider. Hold the preview to compare with the original.',
      'Save as JPEG or PNG.',
    ],
    tip:
        'Use Undo or Reset if an adjustment goes too far. Your original photo is not changed.',
    keywords: ['brightness', 'contrast', 'photo', 'adjust', 'jpeg', 'png'],
  ),
  // Save & Share
  HelpArticle(
    id: 'export',
    categoryId: 'save',
    title: 'Export a PDF',
    summary: 'Choose the settings and check the result first.',
    icon: Icons.picture_as_pdf_outlined,
    steps: [
      'In the editor, tap Export PDF.',
      'Set the name, page size, orientation, margins and quality.',
      'Tap Preview PDF, check the pages, then tap Save to Documents.',
    ],
    tip:
        'Compact quality makes smaller files for sharing. High keeps the most detail.',
    keywords: [
      'pdf',
      'quality',
      'compact',
      'size',
      'a4',
      'letter',
      'margin',
      'orientation',
    ],
  ),
  HelpArticle(
    id: 'files',
    categoryId: 'save',
    title: 'Find, share and save files',
    summary: 'Everything you save appears in Documents.',
    icon: Icons.folder_open,
    steps: [
      'Open Documents, then search or change the sort order.',
      'Tap a file to view it, or use its menu to share, rename or delete.',
      'Use Save a copy to keep a file outside ScanFlow.',
    ],
    tip:
        'Uninstalling ScanFlow removes its documents. Save copies of anything important.',
    keywords: [
      'documents',
      'library',
      'share',
      'rename',
      'delete',
      'save a copy',
      'print',
    ],
  ),
  HelpArticle(
    id: 'protected-pdf',
    categoryId: 'save',
    title: 'Open a password-protected PDF',
    summary: 'Files protected in earlier versions are kept safely.',
    icon: Icons.lock_outline,
    steps: [
      'Open Documents and tap the protected PDF.',
      'Tap Share to send it to a PDF reader, or Save a copy to store it on your phone.',
      'Open it in that PDF reader and enter its password.',
    ],
    tip: 'ScanFlow never changes or removes the protection on these files.',
    limitation:
        'ScanFlow can’t preview or print password-protected PDFs, and it no longer creates new ones.',
    keywords: ['password', 'protected', 'encrypted', 'locked', 'lock'],
  ),
  HelpArticle(
    id: 'drafts',
    categoryId: 'save',
    title: 'Continue an unfinished scan',
    summary: 'Pick up where you left off.',
    icon: Icons.restore,
    steps: [
      'On Home, look under Continue Unfinished Scan.',
      'Tap Captured pages to review photos taken before Done, or tap a draft to reopen its edits.',
      'Save the finished PDF, or delete the draft to discard it.',
    ],
    tip:
        'Camera pages are saved as you capture them, so an interruption doesn’t lose them.',
    keywords: ['draft', 'unfinished', 'recover', 'resume', 'interrupted'],
  ),
  // Extract Text
  HelpArticle(
    id: 'ocr',
    categoryId: 'text',
    title: 'Extract English or Nepali text',
    summary: 'Turn a photo or scan into editable text.',
    icon: Icons.text_fields,
    steps: [
      'Open Extract Text on Home and tap Choose images, or tap the text icon in the editor.',
      'Choose English, Nepali, or Nepali + English, then tap Recognize text.',
      'Review and correct the result. Copy, share, or save it as a UTF-8 text file.',
    ],
    tip:
        'Use a sharp, upright image. Check names, numbers and Devanagari marks before sharing.',
    keywords: [
      'ocr',
      'nepali',
      'english',
      'devanagari',
      'utf-8',
      'text',
      'recognize',
      'copy',
    ],
  ),
  HelpArticle(
    id: 'searchable-pdf',
    categoryId: 'text',
    title: 'Make a searchable PDF',
    summary: 'Add hidden text so PDF readers can search the pages.',
    icon: Icons.manage_search,
    steps: [
      'In Export PDF, turn on Searchable text, then tap Preview PDF.',
      'Wait while each page is read. Tap Cancel recognition to stop.',
      'If recognition fails, try again or tap Export image-only PDF.',
    ],
    tip: 'Searchable text adds recognition time to every page.',
    limitation:
        'The searchable layer supports English (Latin) text only. Nepali searchable PDFs are not supported. For Nepali, use Extract Text and save a UTF-8 text file.',
    keywords: [
      'searchable',
      'search',
      'pdf',
      'text layer',
      'nepali',
      'english',
    ],
  ),
  // QR Scanner
  HelpArticle(
    id: 'qr-scan',
    categoryId: 'qr',
    title: 'Scan a QR code',
    summary: 'Works offline with printed codes and screenshots.',
    icon: Icons.qr_code_scanner,
    steps: [
      'On Home, tap QR Scanner and point the camera at the code.',
      'Use the flashlight in low light, or tap Scan from gallery for a saved image.',
      'To scan again, dismiss the result and point away from the last code first.',
    ],
    tip: 'Scan from gallery works even if camera permission is off.',
    keywords: ['qr', 'code', 'gallery', 'screenshot', 'flashlight', 'torch'],
  ),
  HelpArticle(
    id: 'qr-wifi',
    categoryId: 'qr',
    title: 'Join a Wi-Fi network',
    summary: 'Review the details before Android adds the network.',
    icon: Icons.wifi,
    steps: [
      'Check the network name and security. Tap the eye icon to show the password.',
      'Tap Connect to Wi-Fi and confirm in Android’s dialog.',
      'If Android can’t add it, open Wi-Fi settings and enter the details yourself.',
    ],
    tip:
        'A saved network doesn’t mean you’re connected. Check Android’s Wi-Fi status.',
    keywords: ['wifi', 'wi-fi', 'network', 'password', 'connect'],
  ),
  HelpArticle(
    id: 'qr-safety',
    categoryId: 'qr',
    title: 'Use QR results safely',
    summary: 'Check before you open links or use payment details.',
    icon: Icons.verified_user_outlined,
    steps: [
      'Read the full web address before you open a website.',
      'For payment codes, check the recipient, then use Copy payment details.',
      'Use Result options to see the exact content. Share it only if you trust the source.',
    ],
    tip: 'ScanFlow keeps no QR history and never makes payments.',
    keywords: ['link', 'url', 'website', 'payment', 'safety', 'trust'],
  ),
  // Remove BG
  HelpArticle(
    id: 'bg-remove',
    categoryId: 'bg',
    title: 'Remove a background',
    summary: 'Isolate the subject of a photo on your device.',
    icon: Icons.layers_clear_outlined,
    steps: [
      'Open Remove BG and tap Choose image. Processing starts automatically.',
      'Tap the compare icon to switch between the original and the cutout.',
      'Choose Backdrop › Transparent, then tap Export image to save a PNG.',
    ],
    tip:
        'The checkerboard shows transparent areas. Your original photo is not changed.',
    keywords: [
      'background',
      'remove',
      'cutout',
      'transparent',
      'png',
      'subject',
    ],
  ),
  HelpArticle(
    id: 'bg-refine',
    categoryId: 'bg',
    title: 'Refine the edges',
    summary: 'Paint to fix what the automatic cutout missed.',
    icon: Icons.brush_outlined,
    steps: [
      'Use Move to zoom and pan. Choose Restore or Remove to paint.',
      'Adjust Brush size. Restore brings pixels back; Remove hides them.',
      'Use Undo and Redo, or Reset mask under Image options. Use Refine to soften edges.',
    ],
    tip:
        'Your edit stays while you switch tabs. Choosing a new image replaces it.',
    keywords: [
      'refine',
      'brush',
      'restore',
      'mask',
      'edges',
      'feather',
      'undo',
    ],
  ),
  HelpArticle(
    id: 'bg-replace',
    categoryId: 'bg',
    title: 'Replace or blur the background',
    summary: 'Put a new backdrop behind the subject.',
    icon: Icons.wallpaper,
    steps: [
      'With the cutout showing, tap Backdrop.',
      'Choose Solid color, Custom image, or Blur original background.',
      'Tap Transparent to go back to no background, then Export image.',
    ],
    tip: 'A custom image is cropped to fill the photo’s shape.',
    keywords: [
      'backdrop',
      'replace',
      'blur',
      'color',
      'colour',
      'custom image',
    ],
  ),
  // Troubleshooting
  HelpArticle(
    id: 't-camera',
    categoryId: troubleshootingId,
    title: 'The camera doesn’t open',
    summary: 'Check permission or import instead.',
    icon: Icons.no_photography_outlined,
    steps: [
      'Open Android Settings › Apps › ScanFlow › Permissions and allow Camera.',
      'Close other apps that may be using the camera.',
      'Meanwhile, use Import Images on Home.',
    ],
    tip: 'ScanFlow uses the camera only while a scan or QR screen is open.',
    keywords: ['camera', 'permission', 'black screen'],
  ),
  HelpArticle(
    id: 't-detect',
    categoryId: troubleshootingId,
    title: 'The page outline is wrong',
    summary: 'Help detection find the edges.',
    icon: Icons.crop_free,
    steps: [
      'Place the page on a plain surface that contrasts with the paper.',
      'Avoid glare: change the angle or move away from direct light.',
      'Adjust the corners by hand on the crop screen.',
    ],
    tip: 'Leave a little space around the page when you capture it.',
    keywords: ['detection', 'outline', 'glare', 'edges', 'crop', 'corners'],
  ),
  HelpArticle(
    id: 't-slow',
    categoryId: troubleshootingId,
    title: 'Processing is slow or files are large',
    summary: 'What affects speed and file size.',
    icon: Icons.hourglass_empty,
    steps: [
      'Large photos and many pages take longer. Wait for the progress indicator to finish.',
      'Editor previews depend on the page photo, not on the PDF quality setting.',
      'To make the exported PDF smaller, choose Compact quality in Export PDF.',
    ],
    tip: 'Searchable text adds recognition time to every page.',
    keywords: [
      'slow',
      'speed',
      'size',
      'large',
      'compact',
      'quality',
      'preview',
    ],
  ),
  HelpArticle(
    id: 't-ocr',
    categoryId: troubleshootingId,
    title: 'Text recognition has mistakes',
    summary: 'Improve OCR results.',
    icon: Icons.spellcheck,
    steps: [
      'Use a sharp, well-lit, upright photo.',
      'Choose the right language: English, Nepali, or Nepali + English.',
      'Correct the text before copying or sharing.',
    ],
    tip: 'Crop tightly to the text you need.',
    keywords: ['ocr', 'wrong', 'mistakes', 'accuracy', 'nepali', 'language'],
  ),
  HelpArticle(
    id: 't-lost',
    categoryId: troubleshootingId,
    title: 'I can’t find my scan',
    summary: 'Where saved and unfinished work goes.',
    icon: Icons.search,
    steps: [
      'Saved PDFs and photos are in Documents. Use search there.',
      'Unsaved scans appear on Home under Continue Unfinished Scan.',
      'Files you shared or copied are wherever you saved them.',
    ],
    tip: 'Use Save a copy to keep important files outside the app.',
    keywords: ['lost', 'missing', 'find', 'draft', 'where'],
  ),
];
