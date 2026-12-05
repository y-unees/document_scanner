import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:scanflow/core/models.dart';
import 'package:scanflow/features/ocr/ocr_service.dart';
import 'package:scanflow/features/pdf_export/export_screen.dart';
import 'package:scanflow/features/pdf_export/pdf_service.dart';
import 'package:scanflow/features/settings/preferences.dart';

const _word = (
  text: 'Invoice Café',
  box: Rect.fromLTRB(20, 30, 120, 50),
  block: 0,
  line: 0,
  confidence: 99.0,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('OCR bounds map to the fitted image with a PDF bottom-left origin', () {
    const page = OcrPage(200, 100, 'Invoice Café', [_word]);
    final wide = mapOcrBox(_word, page, const PdfPoint(400, 200));
    expect(
      [wide.left, wide.bottom, wide.width, wide.height],
      [40, 100, 200, 40],
    );
    final portrait = mapOcrBox(_word, page, const PdfPoint(100, 50));
    expect(
      [portrait.left, portrait.bottom, portrait.width, portrait.height],
      [10, 25, 50, 10],
    );
    expect(canEncodeSearchableWord('Café'), isTrue);
    expect(canEncodeSearchableWord('नेपाली'), isFalse);
  });

  test(
    'PDF export emits invisible text operators over rotated multi-page scans',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'scanflow-searchable-',
      );
      addTearDown(() => folder.delete(recursive: true));
      final original = File('${folder.path}/scan.jpg');
      await original.writeAsBytes(
        img.encodeJpg(img.Image(width: 200, height: 100)),
      );
      final page = ScanPage(
        original.path,
        original.path,
        fullCrop,
        DocFilter.original,
      );
      final output = File('${folder.path}/scan.pdf');
      const options = (
        paper: Paper.a4,
        quality: PdfQuality.standard,
        marginMm: 12.0,
      );
      const first = OcrPage(200, 100, 'Invoice Café', [_word]);
      const second = OcrPage(100, 200, 'PageTwo', [
        (
          text: 'PageTwo',
          box: Rect.fromLTRB(10, 40, 70, 60),
          block: 0,
          line: 0,
          confidence: null,
        ),
      ]);
      await exportPdf(
        [page, page.edit(turns: 1)],
        options,
        output.path,
        textLayer: [first, second],
      );
      final bytes = await output.readAsBytes();
      final data = latin1.decode(bytes);
      expect(data, startsWith('%PDF-'));
      expect(RegExp(r'/Type\s*/Page\b').allMatches(data), hasLength(2));
      final decoded = <String>[];
      for (final match in RegExp(r'stream\r?\n').allMatches(data)) {
        final end = data.indexOf('endstream', match.end);
        if (end < 0 || match.end >= end) continue;
        try {
          decoded.add(
            latin1.decode(zlib.decode(bytes.sublist(match.end, end))),
          );
        } on FormatException {
          // Some PDF streams contain raw JPEG or object data.
        }
      }
      expect(decoded.where((stream) => stream.contains('3 Tr')), hasLength(2));
      final qa = Platform.environment['SCANFLOW_SEARCHABLE_QA'];
      if (qa != null) await output.copy(qa);
      await expectLater(
        exportPdf([page], options, output.path, textLayer: []),
        throwsFormatException,
      );
    },
  );

  testWidgets(
    'Searchable export offers cancellation and an explicit image-only fallback on OCR failure',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1050);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ocr = _FailingOcr();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ocrServiceProvider.overrideWithValue(ocr),
            preferencesProvider.overrideWith(_Defaults.new),
          ],
          child: MaterialApp(
            home: ExportScreen(
              request: PdfExportRequest([
                ScanPage('test.jpg', 'test.jpg', fullCrop, DocFilter.original),
              ], null),
            ),
          ),
        ),
      );
      final setting = find.text('Searchable text');
      await tester.scrollUntilVisible(
        setting,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(setting);
      final preview = find.text('Preview PDF');
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pump();
      expect(find.text('Recognizing page 1 of 1'), findsOneWidget);
      final cancel = find.text('Cancel recognition');
      await tester.ensureVisible(cancel);
      await tester.tap(cancel);
      await tester.pump();
      expect(ocr.job!.cancelled, isTrue);
      ocr.response.completeError(const OcrCancelled());
      await tester.pumpAndSettle();
      expect(find.text('Export image-only PDF'), findsNothing);
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pump();
      ocr.response.completeError(
        const FormatException('Synthetic OCR failure.'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Synthetic OCR failure.'), findsOneWidget);
      expect(find.text('Export image-only PDF'), findsOneWidget);
      expect(find.text('Preview PDF'), findsOneWidget);
    },
  );
}

class _Defaults extends PreferencesController {
  @override
  Future<Preferences> build() async => const Preferences();
}

class _FailingOcr extends OcrService {
  OcrJob? job;
  late Completer<OcrPage> response;
  @override
  Future<OcrPage> recognize(OcrInput input, OcrLanguage language, OcrJob job) {
    this.job = job;
    response = Completer<OcrPage>();
    return response.future;
  }
}
