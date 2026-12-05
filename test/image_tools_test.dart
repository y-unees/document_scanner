import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/core/image_processing.dart';
import 'package:scanflow/core/models.dart';
import 'package:scanflow/core/workspace.dart';
import 'package:scanflow/features/image_tools/image_tools_screen.dart';
import 'package:scanflow/features/image_tools/image_tools_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const path = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('image dimensions preserve aspect and reject invalid bounds', () {
    expect(
      utilityDimensions(400, 200, (
        width: 200,
        height: 200,
        percent: null,
        locked: true,
      )),
      (200, 100),
    );
    expect(
      utilityDimensions(400, 200, (
        width: null,
        height: null,
        percent: 25,
        locked: true,
      )),
      (100, 50),
    );
    expect(
      utilityDimensions(400, 200, (
        width: 80,
        height: 90,
        percent: null,
        locked: false,
      )),
      (80, 90),
    );
    expect(
      () => utilityDimensions(400, 200, (
        width: 0,
        height: 1,
        percent: null,
        locked: true,
      )),
      throwsFormatException,
    );
  });

  test(
    'image tools encode real JPEG and PNG files, strip metadata and preserve the source',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'scanflow-image-tools-',
      );
      addTearDown(() => folder.delete(recursive: true));
      final input = File('${folder.path}/source.png');
      final transparent = img.Image(width: 48, height: 24, numChannels: 4);
      transparent.textData = {'description': 'private fixture'};
      img.fill(transparent, color: img.ColorRgba8(4, 8, 34, 0));
      final original = img.encodePng(transparent);
      await input.writeAsBytes(original);
      final png = File('${folder.path}/converted.png');
      final jpeg = File('${folder.path}/converted.jpg');
      expect(
        await writeUtilityImage(
          input.path,
          png.path,
          format: PhotoFormat.png,
          quality: 80,
          resize: (width: null, height: null, percent: 50, locked: true),
        ),
        (24, 12),
      );
      final rgba = img.decodePng(await png.readAsBytes())!;
      expect(rgba.getPixel(0, 0).a, 0);
      expect(rgba.textData, isNull);
      await writeUtilityImage(
        input.path,
        jpeg.path,
        format: PhotoFormat.jpg,
        quality: 55,
      );
      final rgb = img.decodeJpg(await jpeg.readAsBytes())!;
      expect(rgb.getPixel(0, 0).r, 255);
      expect(rgb.hasAlpha, isFalse);
      expect(await input.readAsBytes(), orderedEquals(original));

      final camera = img.Image(width: 40, height: 80)
        ..exif.imageIfd.orientation = 6;
      final oriented = File('${folder.path}/camera.jpg')
        ..writeAsBytesSync(img.encodeJpg(camera));
      expect(
        await writeUtilityImage(
          oriented.path,
          jpeg.path,
          format: PhotoFormat.jpg,
          quality: 100,
        ),
        (80, 40),
      );
      expect(
        img.decodeJpg(await jpeg.readAsBytes())!.exif.imageIfd.orientation,
        isNull,
      );
    },
  );

  test(
    'batch preserves order, measures actual bytes, handles collisions and cancels',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'scanflow-image-batch-',
      );
      messenger.setMockMethodCallHandler(path, (_) async => folder.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(path, null);
        await folder.delete(recursive: true);
      });
      final input = File('${folder.path}/scan.png')
        ..writeAsBytesSync(img.encodePng(img.Image(width: 40, height: 25)));
      final invalid = File('${folder.path}/invalid.png')
        ..writeAsStringSync('broken');
      final images = [
        XFile(input.path),
        XFile(invalid.path),
        XFile(input.path),
      ];
      final workspace = await Workspace.create();
      final progress = <int>[];
      final result = await processImages(
        images,
        workspace,
        tool: ImageTool.compress,
        format: UtilityFormat.jpeg,
        quality: 70,
        cancelled: () => false,
        onPage: progress.add,
      );
      expect(progress, [1, 2, 3]);
      expect(result.failed, 1);
      expect(result.results.map((item) => item.name), [
        'scan-compressed.jpg',
        'scan-compressed-2.jpg',
      ]);
      for (final item in result.results) {
        expect(item.before, await input.length());
        expect(item.after, await File(item.path).length());
      }
      await workspace.dispose();
      final cancelled = await Workspace.create();
      var stop = false;
      await expectLater(
        processImages(
          images,
          cancelled,
          tool: ImageTool.compress,
          format: UtilityFormat.jpeg,
          quality: 70,
          cancelled: () => stop,
          onPage: (_) => stop = true,
        ),
        throwsA(isA<ImageWorkCancelled>()),
      );
      expect(await cancelled.directory.list().isEmpty, isTrue);
      await cancelled.dispose();
    },
  );

  testWidgets(
    'Image Tools switches from compression to contextual resize and format controls',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: ImageToolsScreen()));
      expect(find.text('Quality · 80%'), findsOneWidget);
      await tester.tap(find.byType(DropdownButton<ImageTool>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resize').last);
      await tester.pumpAndSettle();
      expect(find.text('Lock aspect ratio'), findsOneWidget);
      expect(find.text('Quality · 80%'), findsNothing);
      await tester.tap(find.text('Resize by percentage'));
      await tester.pumpAndSettle();
      expect(find.text('Percent'), findsOneWidget);
      expect(find.text('Height'), findsNothing);
      await tester.tap(find.byType(DropdownButton<UtilityFormat>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PNG').last);
      await tester.pumpAndSettle();
      expect(
        find.text('JPEG fills transparent areas with white.'),
        findsNothing,
      );
      final button = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Process images'),
      );
      expect(button.onPressed, isNull);
    },
  );
}
