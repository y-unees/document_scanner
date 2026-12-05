import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/core/image_processing.dart';
import 'package:scanflow/core/subject_mask_editor.dart';

Uint8List mask() => Uint8List.fromList(
  List.generate(
    subjectModelEdge * subjectModelEdge,
    (i) => switch (i % subjectModelEdge) {
      < 80 => 0,
      < 240 => 128,
      _ => 255,
    },
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('brush history restores and removes pixels in image-local space', () {
    final prediction = mask();
    final editor = SubjectMaskEditor(prediction);
    const canvas = Size(200, 100);
    int alpha(int x, int y) => editor.mask[y * subjectModelEdge + x];
    editor.dab(const Offset(25, 50), canvas, radius: .08, restore: true);
    editor.dab(const Offset(75, 50), canvas, radius: .08, restore: true);
    editor.finishStroke();
    expect(alpha(40, 160), 255);
    expect(alpha(75, 160), 255);
    expect(alpha(40, 80), 0);
    editor.dab(const Offset(175, 50), canvas, radius: .08, restore: false);
    editor.finishStroke();
    expect(alpha(280, 160), 0);
    editor.undo();
    expect(alpha(280, 160), 255);
    editor.redo();
    expect(alpha(280, 160), 0);
    editor.reset();
    expect(editor.mask, orderedEquals(prediction));
    editor.undo();
    expect(alpha(280, 160), 0);
    editor.dab(const Offset(25, 50), canvas, radius: .08, restore: false);
    editor.finishStroke(cancel: true);
    expect(alpha(40, 160), 255);
    expect(prediction[160 * subjectModelEdge + 40], 0);
  });

  test(
    'composites an edited mask over solid, image and blur backgrounds',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'scanflow-refine-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final photo = img.Image(width: 60, height: 100);
      img.fill(photo, color: img.ColorRgb8(210, 50, 70));
      final backdrop = img.Image(width: 90, height: 40);
      img.fill(backdrop, color: img.ColorRgb8(20, 200, 50));
      final path = '${temporary.path}/background.png';
      await File(path).writeAsBytes(img.encodePng(backdrop));
      final editor = SubjectMaskEditor(mask());
      editor.dab(
        const Offset(53, 50),
        const Size(60, 100),
        radius: .06,
        restore: false,
      );
      editor.finishStroke();
      final source = '${temporary.path}/source.png';
      final original = img.encodePng(photo);
      await File(source).writeAsBytes(original);
      final output = '${temporary.path}/export.png';
      await exportSubjectPng(source, output, editor.mask);
      final cutout = img.decodePng(await File(output).readAsBytes())!;
      expect(cutout.getPixel(53, 50).a, 0);
      expect(cutout.getPixel(53, 10).a, 255);
      for (final (background, red) in <(SubjectBackground, int)>[
        ((color: 0x112233, path: null, blur: false), 17),
        ((color: null, path: path, blur: false), 20),
        ((color: null, path: null, blur: true), 210),
      ]) {
        final result = img.decodePng(
          await renderSubjectPreview(
            original,
            editor.mask,
            background: background,
          ),
        )!;
        expect(result.getPixel(5, 10).r, red);
        expect(result.getPixel(5, 10).a, 255);
        expect(result.getPixel(53, 10).r, 210);
      }
      expect(await File(source).readAsBytes(), orderedEquals(original));
    },
  );

  test('mask maps to both portrait and landscape with soft alpha', () {
    for (final (width, height) in [(40, 90), (90, 40)]) {
      final photo = img.Image(width: width, height: height, numChannels: 4);
      img.fill(photo, color: img.ColorRgba8(205, 85, 15, 192));
      final cutout = applySubjectMask(photo, mask());
      expect(cutout.getPixel(2, height ~/ 2).a, 0);
      expect(cutout.getPixel(2, height ~/ 2).r, 0);
      expect(cutout.getPixel(width ~/ 2, height ~/ 2).a, 96);
      expect(cutout.getPixel(width ~/ 2, height ~/ 2).r, 205);
      expect(cutout.getPixel(width - 2, height ~/ 2).a, 192);
      expect(
        () => applySubjectMask(photo, Uint8List(3)),
        throwsFormatException,
      );
    }
  });

  test(
    'preview and transparent PNG export follow EXIF and preserve source bytes',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'scanflow-cutout-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final source = File('${temporary.path}/original.jpg');
      final output = File('${temporary.path}/output.png');
      final photo = img.Image(width: 1080, height: 720);
      img.fill(photo, color: img.ColorRgb8(175, 125, 100));
      photo.exif.imageIfd.orientation = 6;
      final original = img.encodeJpg(photo);
      await source.writeAsBytes(original);
      final prepared = await prepareSubjectImage(source.path);
      expect((prepared.width, prepared.height), (667, 1000));
      expect(prepared.rgb.length, 320 * 320 * 3);
      final preview = img.decodePng(
        await renderSubjectPreview(prepared.original, mask()),
      )!;
      expect(preview.getPixel(0, 1).a, 0);
      expect(preview.getPixel(preview.width ~/ 2, 1).a, 128);
      await exportSubjectPng(source.path, output.path, mask());
      final png = img.decodePng(await output.readAsBytes())!;
      expect((png.width, png.height), (720, 1080));
      expect(png.numChannels, 4);
      expect(png.getPixel(0, 1).a, 0);
      expect(png.getPixel(png.width ~/ 2, 1).a, 128);
      expect(png.getPixel(png.width - 1, 1).a, 255);
      expect(await source.readAsBytes(), orderedEquals(original));
    },
  );
}
