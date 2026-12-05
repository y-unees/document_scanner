import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/core/image_processing.dart';
import 'package:scanflow/core/models.dart';
import 'package:scanflow/features/document_library/library_store.dart';
import 'package:scanflow/features/pdf_export/pdf_service.dart';
import 'package:scanflow/features/scanner/document_geometry.dart';

void main() {
  test('explicit PDF orientation overrides the image aspect ratio', () {
    const options = (
      paper: Paper.a4,
      quality: PdfQuality.standard,
      marginMm: 8.0,
    );
    final portrait = pageFormat(
      options,
      1900,
      850,
      orientation: PdfOrientation.portrait,
    );
    final landscape = pageFormat(
      options,
      850,
      1900,
      orientation: PdfOrientation.landscape,
    );
    expect(portrait.width, lessThan(portrait.height));
    expect(landscape.width, greaterThan(landscape.height));
    expect(portrait.marginTop, landscape.marginTop);
  });
  late Directory directory;
  setUp(
    () async =>
        directory = await Directory.systemTemp.createTemp('scanflow-test-'),
  );
  tearDown(() async => directory.delete(recursive: true));

  test(
    'detects a bright sheet, rejects blank scenes, and validates manual corners',
    () {
      final image = img.Image(width: 240, height: 320);
      img.fill(image, color: img.ColorRgb8(31, 39, 42));
      expect(detectBoundary(image), isNull);
      img.fillRect(
        image,
        x1: 32,
        y1: 38,
        x2: 208,
        y2: 275,
        color: img.ColorRgb8(244, 240, 235),
      );
      final crop = detectBoundary(image)!;
      expect(validCrop(crop), isTrue);
      expect(crop[0].dx, closeTo(32 / 239, .02));
      expect(crop[0].dy, closeTo(38 / 319, .02));
      expect(crop[2].dx, closeTo(208 / 239, .02));
      expect(crop[2].dy, closeTo(275 / 319, .02));
      expect(validCrop([crop[0], crop[2], crop[1], crop[3]]), isFalse);
    },
  );

  test('maps all four corners of a trapezoid into a rectangle', () {
    final source = img.Image(width: 101, height: 101);
    const crop = [
      Offset(.1, .2),
      Offset(.8, .1),
      Offset(.9, .8),
      Offset(.2, .9),
    ];
    for (var i = 0; i < crop.length; i++) {
      final point = crop[i];
      source.setPixelRgb(
        (point.dx * 100).round(),
        (point.dy * 100).round(),
        (i + 1) * 50,
        150,
        200,
      );
    }
    final corrected = rectify(source, crop);
    expect(corrected.width, 72);
    expect(corrected.height, 72);
    expect(corrected.getPixel(0, 0).r, closeTo(50, 1));
    expect(corrected.getPixel(71, 0).r, closeTo(100, 1));
    expect(corrected.getPixel(71, 71).r, closeTo(150, 1));
    expect(corrected.getPixel(0, 71).r, closeTo(200, 1));
  });

  test(
    'documents normalize EXIF, whiten transparency, rotate, and filter pixels',
    () async {
      final rgba = img.Image(width: 48, height: 72, numChannels: 4);
      img.fill(rgba, color: img.ColorRgba8(240, 0, 0, 0));
      img.fillRect(
        rgba,
        x1: 8,
        y1: 18,
        x2: 23,
        y2: 54,
        color: img.ColorRgba8(33, 53, 12, 255),
      );
      final transparent = File('${directory.path}/alpha.png')
        ..writeAsBytesSync(img.encodePng(rgba));
      final source = ScanPage(
        transparent.path,
        '',
        fullCrop,
        DocFilter.binary,
        turns: 1,
      );
      final processed = renderDocument(source, null);
      expect((processed.width, processed.height), (72, 48));
      expect(processed.getPixel(0, 0).r, 255);
      expect(processed.getPixel(30, 12).r, 0);
      expect(processed.getPixel(30, 12).g, 0);

      final jpeg = img.Image(width: 48, height: 72);
      jpeg.exif.imageIfd.orientation = 6;
      final tagged = File('${directory.path}/orientation.jpg')
        ..writeAsBytesSync(img.encodeJpg(jpeg));
      final thumb = '${directory.path}/thumbnail.png';
      await prepareSource(tagged.path, thumb, detect: false);
      final normalized = img.decodePng(File(thumb).readAsBytesSync())!;
      expect((normalized.width, normalized.height), (72, 48));
      final exported = '${directory.path}/orientation-export.jpg';
      await exportPhoto(tagged.path, exported, (
        values: {},
        automatic: false,
      ), PhotoFormat.jpg);
      final output = img.decodeJpg(File(exported).readAsBytesSync())!;
      expect((output.width, output.height), (72, 48));
      expect(output.exif.imageIfd.orientation, isNull);
    },
  );

  test(
    'previews and exports a 12-megapixel photo without changing the source',
    () async {
      final source = img.Image(width: 4032, height: 3024, numChannels: 4);
      img.fill(source, color: img.ColorRgba8(140, 120, 100, 119));
      source.setPixelRgba(0, 0, 255, 0, 0, 0);
      final original = img.encodePng(source);
      final input = File('${directory.path}/photo.png')
        ..writeAsBytesSync(original);
      final preview = File('${directory.path}/photo-preview.png');
      final png = File('${directory.path}/enhanced.png');
      final jpg = File('${directory.path}/enhanced.jpg');
      final edits = (values: {Adjustment.exposure: -1.0}, automatic: false);
      await prepareSource(input.path, preview.path, detect: false);
      final thumbnail = img.decodePng(preview.readAsBytesSync())!;
      expect((thumbnail.width, thumbnail.height), (1000, 750));
      await exportPhoto(input.path, png.path, edits, PhotoFormat.png);
      await exportPhoto(input.path, jpg.path, edits, PhotoFormat.jpg);

      final enhanced = img.decodePng(png.readAsBytesSync())!;
      expect((enhanced.width, enhanced.height), (4032, 3024));
      expect(enhanced.getPixel(500, 500).r, 70);
      expect(enhanced.getPixel(500, 500).a, 119);
      expect(enhanced.getPixel(0, 0).a, 0);
      final flattened = img.decodeJpg(jpg.readAsBytesSync())!;
      expect(flattened.hasAlpha, isFalse);
      expect(flattened.getPixel(500, 500).r, closeTo(169, 2));
      expect(input.readAsBytesSync(), orderedEquals(original));
    },
  );

  test('generates single-page and mixed-orientation multi-page PDFs', () async {
    final source = img.Image(width: 750, height: 1250);
    img.fill(source, color: img.ColorRgb8(76, 90, 100));
    final input = File('${directory.path}/document.jpg')
      ..writeAsBytesSync(img.encodeJpg(source));
    final pdf = File('${directory.path}/scan.pdf');
    final first = ScanPage(input.path, '', fullCrop, DocFilter.gray);
    final second = first.edit(turns: 1, filter: DocFilter.color);
    const settings = (
      paper: Paper.letter,
      quality: PdfQuality.low,
      marginMm: 8.0,
    );

    int countPages() => RegExp(
      r'/Type\s*/Page\b',
    ).allMatches(latin1.decode(pdf.readAsBytesSync())).length;
    await exportPdf([first], settings, pdf.path);
    expect(countPages(), 1);
    await exportPdf([second, first], settings, pdf.path);
    expect(countPages(), 2);
    final payload = latin1.decode(pdf.readAsBytesSync());
    expect(payload, startsWith('%PDF-'));
    expect(payload, matches(RegExp(r'/MediaBox\s*\[\s*0\s+0\s+792\s+612')));
    expect(payload, matches(RegExp(r'/MediaBox\s*\[\s*0\s+0\s+612\s+792')));
  });

  test(
    'persists the library across provider restarts, then renames and deletes',
    () async {
      final libraryFolder = Directory('${directory.path}/library');
      final source = File('${directory.path}/placeholder.pdf')
        ..writeAsStringSync('%PDF-');
      ProviderContainer open() => ProviderContainer(
        overrides: [
          libraryDirectoryProvider.overrideWithValue(() async => libraryFolder),
        ],
      );
      final first = open();
      expect(await first.read(libraryProvider.future), isEmpty);
      final saved = await first
          .read(libraryProvider.notifier)
          .save(source, 'Test/receipt', 'pdf', pages: 2);
      first.dispose();

      final second = open();
      addTearDown(second.dispose);
      final restored = (await second.read(libraryProvider.future)).single;
      expect(restored.name, 'Test_receipt.pdf');
      expect(restored.bytes, 5);
      expect(restored.pages, 2);
      expect(
        await restored.file.resolveSymbolicLinks(),
        await saved.file.resolveSymbolicLinks(),
      );
      expect(await restored.file.readAsString(), '%PDF-');
      final library = second.read(libraryProvider.notifier);
      final renamed = await library.rename(restored, 'November.pdf');
      expect(
        (await second.read(libraryProvider.future)).single.name,
        'November.pdf',
      );
      await library.delete(renamed);
      expect(await second.read(libraryProvider.future), isEmpty);
      expect(await source.exists(), isTrue);
    },
  );
}
