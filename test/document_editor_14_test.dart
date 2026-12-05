import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/core/document_cleanup.dart';
import 'package:scanflow/core/image_processing.dart';
import 'package:scanflow/core/latest_preview.dart';
import 'package:scanflow/core/models.dart';
import 'package:scanflow/features/document_editor/document_viewport.dart';
import 'package:scanflow/features/document_editor/preview_waveform.dart';
import 'package:scanflow/features/document_editor/smart_eraser_screen.dart';
import 'package:scanflow/features/pdf_export/pdf_service.dart';

img.Image paperWithSpot() {
  final paper = img.Image(width: 180, height: 240);
  img.fill(paper, color: img.ColorRgb8(244, 242, 235));
  img.fillCircle(
    paper,
    x: 26,
    y: 43,
    radius: 5,
    color: img.ColorRgb8(95, 70, 55),
  );
  return paper;
}

const spot = CleanupStroke([Offset(26 / 179, 43 / 239)], .045);

void main() {
  testWidgets(
    'swipes at default zoom and pans without switching pages while zoomed',
    (tester) async {
      final steps = <int>[];
      Widget build(int page) => MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            height: 300,
            child: DocumentViewport(
              key: ValueKey(page),
              onStep: steps.add,
              child: const ColoredBox(color: Colors.white),
            ),
          ),
        ),
      );
      await tester.pumpWidget(build(0));
      final viewer = find.byType(InteractiveViewer);
      final center = tester.getCenter(viewer);
      double scale() => tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!
          .value
          .getMaxScaleOnAxis();
      await tester.dragFrom(center, const Offset(-110, 0));
      expect(steps, [1]);
      await tester.dragFrom(center, const Offset(110, 0));
      expect(steps, [1, -1]);
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(scale(), closeTo(2.5, .01));
      final matrix = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!;
      final before = matrix.value.getTranslation().x;
      await tester.dragFrom(center, const Offset(-110, 0));
      expect(matrix.value.getTranslation().x, lessThan(before));
      expect(steps, [1, -1]);
      await tester.pumpAndSettle();
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(scale(), closeTo(1, .01));
      final a = await tester.startGesture(
        center - const Offset(30, 0),
        pointer: 1,
      );
      final b = await tester.startGesture(
        center + const Offset(30, 0),
        pointer: 2,
      );
      await a.moveBy(const Offset(-80, 0));
      await b.moveBy(const Offset(80, 0));
      expect(scale(), greaterThan(1.3));
      await a.moveBy(const Offset(80, 0));
      await b.moveBy(const Offset(-80, 0));
      expect(scale(), lessThan(1.35));
      await a.up();
      await b.up();
      expect(steps, [1, -1]);
      await tester.pumpWidget(build(1));
      expect(scale(), 1);
      await tester.pump(const Duration(milliseconds: 350));
    },
  );

  testWidgets('preview waveform delays, stops, and respects reduced motion', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Future<void> show(bool waiting) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Center(child: PreviewWaveform(waiting: waiting)),
        ),
      ),
    );
    final waveform = find.bySemanticsLabel('Updating preview');
    await show(true);
    await tester.pump(const Duration(milliseconds: 149));
    expect(waveform, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(waveform, findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
    await show(false);
    expect(waveform, findsNothing);
    semantics.dispose();
  });

  test(
    'blank fill only changes selected pixels and correction can remove the mask',
    () {
      final paper = paperWithSpot();
      final before = img.Image.from(paper);
      final plan = planCleanup(paper, [spot])!;
      applyCleanup(paper, plan);
      expect(paper.getPixel(26, 43).r, 244);
      for (final pixel in paper) {
        if (plan.labels[pixel.y * plan.width + pixel.x] == 0) {
          expect(pixel.r, before.getPixel(pixel.x, pixel.y).r);
        }
      }
      expect(
        planCleanup(before, [
          spot,
          CleanupStroke(spot.points, .06, erase: true),
        ]),
        isNull,
      );
    },
  );

  test('cleanup rejects thin print and oversized masks', () {
    final paper = paperWithSpot();
    img.drawLine(
      paper,
      x1: 86,
      x2: 94,
      y1: 120,
      y2: 120,
      color: img.ColorRgb8(20, 20, 20),
    );
    expect(
      () => planCleanup(paper, [
        const CleanupStroke([Offset(.5, .5)], .065),
      ]),
      throwsFormatException,
    );
    expect(
      () => planCleanup(paper, [
        const CleanupStroke([Offset(.5, .5)], .3),
      ]),
      throwsFormatException,
    );
  });

  test(
    'worker matches uncached filter and invalidates geometry, mask and filter keys',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'scanflow-preview-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final source = File('${directory.path}/page.png')
        ..writeAsBytesSync(img.encodePng(paperWithSpot()));
      final page = ScanPage(
        source.path,
        source.path,
        fullCrop,
        DocFilter.shadow,
      );
      final worker = DocumentPreviewWorker();
      addTearDown(worker.close);
      expect(await worker.render(page), await documentPreview(page));
      final queue = LatestPreview<Uint8List>();
      final original = queue.submit(() => worker.render(page));
      final stale = queue.submit(
        () => worker.render(page.edit(filter: DocFilter.gray)),
      );
      final latest = queue.submit(
        () => worker.render(page.edit(filter: DocFilter.binary)),
      );
      expect(await stale, isNull);
      await original;
      expect(
        await latest,
        await documentPreview(page.edit(filter: DocFilter.binary)),
      );
      final cleaned = page.withCleanup(planCleanup(paperWithSpot(), [spot]));
      expect(documentPreviewKey(page), isNot(documentPreviewKey(cleaned)));
      expect(
        documentPreviewKey(cleaned),
        isNot(documentPreviewKey(cleaned.edit(turns: 1))),
      );
      final untouched = cleaned.edit(crop: [...fullCrop]);
      expect(untouched.cleanup, same(cleaned.cleanup));
      final recropped = cleaned.edit(
        crop: [const Offset(.01, 0), ...fullCrop.skip(1)],
      );
      expect(recropped.cleanup, isNull);
      expect(
        documentPreviewKey(page),
        isNot(documentPreviewKey(page.edit(crop: recropped.crop))),
      );
      final rotated = cleaned.edit(turns: 1, filter: DocFilter.original);
      final result = img.decodeJpg(await worker.render(rotated))!;
      expect((result.width, result.height), (240, 180));
      expect(result.getPixel(196, 26).r, closeTo(244, 3));
      expect(
        await worker.thumbnails(rotated),
        hasLength(DocFilter.values.length),
      );
    },
  );

  test(
    'two-page PDF embeds confirmed cleanup while preserving original bytes',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'scanflow-cleanup-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final paper = paperWithSpot();
      final original = img.encodePng(paper);
      final source = File('${directory.path}/original.png')
        ..writeAsBytesSync(original);
      final page = ScanPage(
        source.path,
        source.path,
        fullCrop,
        DocFilter.original,
      );
      final output = File('${directory.path}/document.pdf');
      await exportPdf(
        [
          page.withCleanup(planCleanup(paper, [spot])),
          page,
        ],
        (paper: Paper.original, quality: PdfQuality.high, marginMm: 0.0),
        output.path,
      );
      final pdf = output.readAsBytesSync();
      final embedded = <img.Image>[];
      for (var i = 0; i < pdf.length - 2; i++) {
        if (pdf[i] != 255 || pdf[i + 1] != 216 || pdf[i + 2] != 255) continue;
        final start = i;
        while (i < pdf.length - 1 && (pdf[i] != 255 || pdf[i + 1] != 217)) {
          i++;
        }
        embedded.add(img.decodeJpg(Uint8List.sublistView(pdf, start, i + 2))!);
      }
      expect(embedded, hasLength(2));
      expect(
        embedded.map((image) => image.getPixel(26, 43).r),
        unorderedEquals([closeTo(244, 4), closeTo(95, 14)]),
      );
      expect(source.readAsBytesSync(), original);
    },
  );

  testWidgets('eraser undo, redo and cancel do not commit a selection', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('scanflow-eraser-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final source = File('${directory.path}/page.png')
      ..writeAsBytesSync(img.encodePng(paperWithSpot()));
    final page = ScanPage(
      source.path,
      source.path,
      fullCrop,
      DocFilter.original,
    );
    ScanPage? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () async {
                result = await Navigator.push<ScanPage>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SmartEraserScreen(page: page),
                  ),
                );
              },
              child: const Text('Open'),
            );
          },
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Open'));
      await tester.pump();
      for (
        var i = 0;
        i < 60 && find.byType(InteractiveViewer).evaluate().isEmpty;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.byType(InteractiveViewer)));
    FilledButton apply() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'));
    OutlinedButton preview() => tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Preview cleanup'),
    );
    await tester.pump();
    expect(apply().onPressed, isNull);
    expect(preview().onPressed, isNotNull);
    await tester.tap(find.byTooltip('Undo stroke'));
    await tester.pump();
    expect(preview().onPressed, isNull);
    await tester.tap(find.byTooltip('Redo stroke'));
    await tester.pump();
    expect(preview().onPressed, isNotNull);
    await tester.tap(find.byTooltip('Cancel Smart Eraser'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Open'), findsOneWidget);
  });
}
