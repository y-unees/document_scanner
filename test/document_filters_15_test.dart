import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/core/image_processing.dart';
import 'package:scanflow/core/models.dart';
import 'package:scanflow/features/pdf_export/pdf_service.dart';

const newFilters = [
  DocFilter.cleanPaper,
  DocFilter.inkBoost,
  DocFilter.whiteboard,
];

img.Image testSheet() {
  final sheet = img.Image(width: 240, height: 260);
  for (final pixel in sheet) {
    final light = 171 + pixel.x ~/ 4;
    pixel.setRgb(light + 18, light + 9, light - 5);
  }
  for (var x = 42; x < 190; x++) {
    final light = 171 + x ~/ 4;
    for (var y = 109; y <= 111; y++) {
      sheet.setPixelRgb(x, y, light + 1, light - 8, light - 22);
    }
    for (var y = 144; y <= 148; y++) {
      sheet.setPixelRgb(x, y, 64, 117, 184);
    }
  }
  return sheet;
}

void main() {
  test('legacy filter keys stay available in their original order', () {
    expect(DocFilter.values.take(6).map((filter) => filter.name), [
      'original',
      'color',
      'gray',
      'binary',
      'contrast',
      'shadow',
    ]);
  });

  test(
    'paper, ink and whiteboard filters treat lighting and strokes differently',
    () {
      final dir = Directory.systemTemp.createTempSync('scanflow-filters-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final source = File('${dir.path}/sheet.png')
        ..writeAsBytesSync(img.encodePng(testSheet()));
      final page = ScanPage(
        source.path,
        source.path,
        fullCrop,
        DocFilter.original,
      );
      final original = renderDocument(page, null);
      final paper = renderDocument(
        page.edit(filter: DocFilter.cleanPaper),
        null,
      );
      final ink = renderDocument(page.edit(filter: DocFilter.inkBoost), null);
      final board = renderDocument(
        page.edit(filter: DocFilter.whiteboard),
        null,
      );
      double span(img.Image image) =>
          (image.getPixel(215, 72).luminance - image.getPixel(25, 72).luminance)
              .abs()
              .toDouble();
      num contrast(img.Image image) =>
          image.getPixel(120, 104).luminance -
          image.getPixel(120, 110).luminance;
      num cast(img.Image image) {
        final background = image.getPixel(120, 104);
        return (background.r - background.b).abs();
      }

      expect(span(paper), lessThan(span(original) * .45));
      expect(cast(paper), lessThan(cast(original) / 2));
      expect(contrast(paper), greaterThan(12));
      expect(contrast(ink), greaterThan(contrast(original) + 3));
      expect(ink.getPixel(120, 104).r, original.getPixel(120, 104).r);
      expect(cast(board), lessThan(cast(paper)));
      final blue = board.getPixel(120, 146);
      expect(blue.b - blue.r, greaterThan(80));
      expect(img.encodePng(paper), isNot(img.encodePng(board)));
      expect(
        img.encodePng(paper),
        isNot(
          img.encodePng(
            renderDocument(page.edit(filter: DocFilter.shadow), null),
          ),
        ),
      );
    },
  );

  test(
    'selected thumbnail batches and rotated filtered PDF share the processing path',
    () async {
      final dir = Directory.systemTemp.createTempSync(
        'scanflow-filter-output-',
      );
      addTearDown(() => dir.deleteSync(recursive: true));
      final bytes = img.encodePng(testSheet());
      final input = File('${dir.path}/page.png')..writeAsBytesSync(bytes);
      final page = ScanPage(
        input.path,
        input.path,
        fullCrop,
        DocFilter.original,
        turns: 1,
      );
      final worker = DocumentPreviewWorker();
      addTearDown(worker.close);
      for (final filter in newFilters) {
        final edited = page.edit(filter: filter);
        expect(await worker.render(edited), await documentPreview(edited));
      }
      final first = await worker.thumbnails(
        page,
        filters: [DocFilter.inkBoost, DocFilter.whiteboard],
      );
      final second = await worker.thumbnails(
        page,
        filters: [DocFilter.cleanPaper],
      );
      expect(first.keys, [DocFilter.inkBoost, DocFilter.whiteboard]);
      expect(second.keys, [DocFilter.cleanPaper]);
      expect(first.values.first, isNot(second.values.first));
      final destination = File('${dir.path}/three-filters.pdf');
      await exportPdf(
        [for (final filter in newFilters) page.edit(filter: filter)],
        (paper: Paper.original, quality: PdfQuality.high, marginMm: 0.0),
        destination.path,
      );
      final pdf = destination.readAsBytesSync();
      final encoded = <Uint8List>[];
      for (var i = 0; i < pdf.length - 2; i++) {
        if (pdf[i] != 255 || pdf[i + 1] != 216 || pdf[i + 2] != 255) continue;
        final start = i;
        while (i < pdf.length - 1 && (pdf[i] != 255 || pdf[i + 1] != 217)) {
          i++;
        }
        encoded.add(Uint8List.sublistView(pdf, start, i + 2));
      }
      expect(encoded, hasLength(3));
      final expected = [
        for (final filter in newFilters)
          img.encodeJpg(
            renderDocument(page.edit(filter: filter), null),
            quality: 95,
          ),
      ];
      expect(encoded, unorderedEquals(expected));
      expect(input.readAsBytesSync(), bytes);
    },
  );
}
