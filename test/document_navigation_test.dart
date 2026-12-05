import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/core/image_processing.dart';
import 'package:scanflow/features/document_editor/editor_screen.dart';
import 'package:scanflow/features/document_editor/draft_store.dart';
import 'package:scanflow/features/document_editor/document_viewport.dart';
import 'package:scanflow/features/document_editor/preview_waveform.dart';
import 'package:scanflow/features/document_library/library_store.dart';
import 'package:scanflow/features/qr/qr_scanner_screen.dart';
import 'package:scanflow/features/remove_background/background_toolbar.dart';
import 'package:scanflow/features/remove_background/remove_background_screen.dart';
import 'package:scanflow/features/scanner/camera_screen.dart';
import 'package:scanflow/features/scanner/document_acquisition.dart';
import 'package:scanflow/features/settings/preferences.dart';
import 'package:scanflow/main.dart';

class _EmptyLibrary extends LibraryController {
  @override
  Future<List<LibraryItem>> build() async => [];
}

class _Preferences extends PreferencesController {
  _Preferences(this.theme);
  final ThemeMode theme;

  @override
  Future<Preferences> build() async => Preferences(theme: theme);
}

Future<void> launch(
  WidgetTester tester, {
  Future<List<XFile>> Function(bool)? pick,
  Future<XFile?> Function()? pickCutout,
  DraftStore? draftStore,
  ThemeMode theme = ThemeMode.light,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryProvider.overrideWith(_EmptyLibrary.new),
        preferencesProvider.overrideWith(() => _Preferences(theme)),
        if (pick != null) documentPickerProvider.overrideWithValue(pick),
        if (pickCutout != null)
          removeBackgroundPickerProvider.overrideWithValue(pickCutout),
        if (draftStore != null)
          draftStoreProvider.overrideWith((_) async => draftStore),
      ],
      child: const ScanFlow(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> settleCamera(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

void main() {
  testWidgets(
    'Home recovers captured pages into crop review and confirms draft deletion',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync(
        'scanflow-capture-widget-',
      );
      final store = DraftStore(Directory('${temp.path}/private'));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(channel, (_) async => temp.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        final deadline = Stopwatch()..start();
        while (await temp.exists()) {
          try {
            await temp.delete(recursive: true);
          } on FileSystemException catch (error) {
            if (deadline.elapsed >= const Duration(seconds: 2) ||
                !const [2, 3, 32].contains(error.osError?.errorCode)) {
              rethrow;
            }
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        }
      });
      final source = File('${temp.path}/page.jpg');
      source.writeAsBytesSync(img.encodeJpg(img.Image(width: 92, height: 128)));

      Future<void> waitFor(Finder target) async {
        final deadline = Stopwatch()..start();
        while (deadline.elapsed < const Duration(seconds: 10)) {
          await tester.pump(const Duration(milliseconds: 35));
          if (target.evaluate().isNotEmpty) return;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(target, findsWidgets);
      }

      await tester.runAsync(() async {
        await launch(tester, draftStore: store);
        expect(find.text('Continue Unfinished Scan'), findsNothing);
        await store.startCapture().add(source.path);
        await waitFor(find.text('Captured pages'));
        await tester.tap(find.text('Captured pages'));
        await waitFor(find.text('Apply crop'));
        expect(find.byType(EditorScreen, skipOffstage: false), findsOneWidget);
        expect((await store.list()).single.unreviewed, isFalse);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await waitFor(find.text('Unfinished scan'));
        final delete = find.byWidgetPredicate(
          (widget) =>
              widget is IconButton &&
              widget.tooltip == 'Delete draft' &&
              widget.onPressed != null,
        );
        await waitFor(delete);
        await tester.ensureVisible(delete);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(delete);
        await waitFor(find.text('Delete unfinished scan?'));
        expect(await store.list(), hasLength(1));
        await tester.tap(find.text('Delete'));
        final deadline = Stopwatch()..start();
        while (deadline.elapsed < const Duration(seconds: 10)) {
          await tester.pump(const Duration(milliseconds: 35));
          if ((await store.list()).isEmpty &&
              find.text('Continue Unfinished Scan').evaluate().isEmpty) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(await store.list(), isEmpty);
        expect(find.text('Continue Unfinished Scan'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    },
  );

  for (final (name, width, scale, theme) in [
    ('light standard', 410.0, 1.0, ThemeMode.light),
    ('dark large text', 320.0, 2.0, ThemeMode.dark),
  ]) {
    testWidgets('Quick Tools fits both tiles in two columns with $name', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 960);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await launch(tester, theme: theme);
      final grid = find.byKey(const ValueKey('quick-tools-grid'));
      final tiles = find.descendant(of: grid, matching: find.byType(InkWell));
      final gridWidth = tester.getSize(grid).width;
      expect(tiles, findsNWidgets(2));
      for (final label in ['QR Scanner', 'Extract Text']) {
        final title = find.descendant(of: grid, matching: find.text(label));
        expect(title, findsOneWidget);
        final tile = find.ancestor(of: title, matching: tiles);
        expect(tester.getSize(tile).width, closeTo((gridWidth - 8) / 2, 1));
      }
      expect(
        tester.getTopLeft(tiles.first).dy,
        tester.getTopLeft(tiles.last).dy,
      );
      expect(find.text('Image Tools'), findsNothing);
      expect(find.text('Protect PDF'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final path in ['/image-tools', '/protect-pdf']) {
    testWidgets('$path redirects to Home', (tester) async {
      await launch(tester);
      GoRouter.of(
        tester.element(find.byKey(const ValueKey('quick-tools-grid'))),
      ).go(path);
      await tester.pumpAndSettle();
      expect(find.text('Scan Document'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final inset in [0.0, 48.0]) {
    testWidgets(
      'Settings Help row clears the camera with bottom inset $inset',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 640);
        tester.view.padding = FakeViewPadding(bottom: inset);
        tester.view.viewPadding = FakeViewPadding(bottom: inset);
        addTearDown(tester.view.reset);
        await launch(tester);
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        final settings = find.widgetWithText(AppBar, 'Settings');
        final router = GoRouter.of(tester.element(settings));
        final scrollable = find.byType(Scrollable);
        final scroll = tester.state<ScrollableState>(scrollable).position;
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pumpAndSettle();

        final fab = tester.getRect(find.byType(FloatingActionButton));
        expect(
          tester.getBottomRight(find.byType(AboutListTile)).dy,
          lessThanOrEqualTo(fab.top),
        );
        expect(tester.getBottomRight(scrollable).dy, closeTo(fab.top, 0.1));
        await tester.tapAt(fab.topLeft + const Offset(2, 2));
        await settleCamera(tester);
        expect(router.routeInformationProvider.value.uri.path, '/settings');

        final help = find.widgetWithText(ListTile, 'Help & User Guide');
        await tester.tapAt(tester.getCenter(help));
        await tester.pumpAndSettle();
        expect(find.text('How can we help?'), findsOneWidget);
        expect(find.byType(CameraScreen, skipOffstage: false), findsNothing);
      },
    );
  }

  for (final replace in [false, true]) {
    testWidgets(
      replace
          ? 'Choosing another cutout prompts before discarding edits'
          : 'Remove BG retains the image and edit state across tabs',
      (tester) async {
        final temp = Directory.systemTemp.createTempSync('scanflow-cutout-');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const paths = MethodChannel('plugins.flutter.io/path_provider');
        const segmentation = MethodChannel('app.scanflow/segmentation');
        messenger.setMockMethodCallHandler(paths, (_) async => temp.path);
        var inferences = 0;
        messenger.setMockMethodCallHandler(segmentation, (call) async {
          if (call.method == 'infer') {
            inferences++;
            return Uint8List(subjectModelEdge * subjectModelEdge)
              ..fillRange(0, subjectModelEdge * subjectModelEdge, 255);
          }
          return null;
        });
        addTearDown(() async {
          messenger.setMockMethodCallHandler(paths, null);
          messenger.setMockMethodCallHandler(segmentation, null);
          await temp.delete(recursive: true);
        });
        final image = img.Image(width: 48, height: 64);
        final photo = File('${temp.path}/photo.png')
          ..writeAsBytesSync(img.encodePng(image));
        var picks = 0;
        await launch(
          tester,
          pickCutout: () async {
            picks++;
            return XFile(photo.path);
          },
        );
        await tester.tap(find.text('Remove BG'));
        await tester.pumpAndSettle();

        Future<void> waitUntil(bool Function() ready) async {
          final stop = Stopwatch()..start();
          while (!ready() && stop.elapsed < const Duration(seconds: 10)) {
            await Future<void>.delayed(const Duration(milliseconds: 15));
            await tester.pump(const Duration(milliseconds: 25));
          }
          expect(ready(), isTrue);
        }

        await tester.runAsync(() async {
          final processed = find.bySemanticsLabel('Processed image');
          final undo = find.byWidgetPredicate(
            (widget) =>
                widget is IconButton && widget.tooltip == 'Undo mask edit',
          );
          bool canUndo() => tester.widget<IconButton>(undo).onPressed != null;
          await tester.tap(find.text('Choose image'));
          await waitUntil(() => undo.evaluate().isNotEmpty);
          expect(processed, findsOneWidget);
          await tester.tap(find.byTooltip('Remove'));
          await tester.pumpAndSettle();
          await tester.tap(processed);
          await tester.pump();
          expect(canUndo(), isTrue);

          if (replace) {
            Future<void> chooseAnother() async {
              await tester.tap(find.byTooltip('Image options'));
              await tester.pumpAndSettle();
              await tester.tap(find.text('Choose another image'));
              await tester.pumpAndSettle();
              expect(find.text('Replace current image?'), findsOneWidget);
              expect(find.text('Your edits will be lost.'), findsOneWidget);
              expect(picks, 1);
            }

            await chooseAnother();
            await tester.tap(find.text('Cancel'));
            await tester.pumpAndSettle();
            expect(processed, findsOneWidget);
            expect(canUndo(), isTrue);
            await chooseAnother();
            await tester.tap(find.text('Replace'));
            await waitUntil(
              () =>
                  inferences == 2 &&
                  processed.evaluate().isNotEmpty &&
                  undo.evaluate().isNotEmpty &&
                  !canUndo(),
            );
            expect(processed, findsOneWidget);
            expect(picks, 2);
          } else {
            await tester.tap(find.text('Documents'));
            await tester.pumpAndSettle();
            expect(find.text('Your library is empty'), findsOneWidget);
            await tester.tap(find.text('Remove BG').last);
            await tester.pumpAndSettle();
            expect(processed, findsOneWidget);
            expect(canUndo(), isTrue);
            expect(
              tester
                  .widget<BackgroundToolbar>(find.byType(BackgroundToolbar))
                  .tool,
              BackgroundTool.remove,
            );
            expect(inferences, 1);
          }

          final workspaces = Directory('${temp.path}/scanflow');
          await waitUntil(() => workspaces.listSync().length == 1);
          await tester.pumpWidget(const SizedBox.shrink());
          await waitUntil(() => workspaces.listSync().isEmpty);
        });
      },
    );
  }

  testWidgets('Extract Text opens from the Home Quick Tools grid', (
    tester,
  ) async {
    await launch(tester);
    final entry = find.text('Extract Text');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Choose images'), findsOneWidget);
    expect(find.text('Recognize text'), findsOneWidget);
  });

  testWidgets(
    'Quick Tools opens a standalone QR scanner and back returns Home',
    (tester) async {
      const channel = MethodChannel('app.scanflow/qr');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'cameraPermission');
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await launch(tester);
      final qr = find.text('QR Scanner');
      await tester.ensureVisible(qr);
      await tester.tap(qr);
      await tester.pumpAndSettle();
      expect(find.byType(QrScannerScreen), findsOneWidget);
      expect(find.textContaining('Camera access is off.'), findsOneWidget);
      expect(find.text('Scan from gallery'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(QrScannerScreen), findsNothing);
      expect(find.byType(FloatingActionButton), findsOneWidget);
    },
  );

  testWidgets(
    'Settings and Home open the Help Center and search finds a guide',
    (tester) async {
      await launch(tester, theme: ThemeMode.dark);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      final settings = find.byType(Scrollable).first;
      final help = find.text('Help & User Guide');
      await tester.scrollUntilVisible(help, 300, scrollable: settings);
      await tester.tap(help);
      await tester.pumpAndSettle();
      expect(find.text('How can we help?'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'smart eraser');
      await tester.pumpAndSettle();
      expect(find.text('Browse topics'), findsNothing);
      await tester.tap(find.text('Remove a small mark'));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel(RegExp(r'^Step 1\. Open More page actions')),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);

      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Help'));
      await tester.pumpAndSettle();
      expect(find.text('How can we help?'), findsOneWidget);
    },
  );

  testWidgets('Home camera app bar and system back return directly to Home', (
    tester,
  ) async {
    await launch(tester);
    await tester.tap(find.text('Scan Document'));
    await tester.tap(
      find.text('Scan Document'),
    ); // Repeat before the next frame.
    await settleCamera(tester);
    expect(find.byType(CameraScreen), findsOneWidget);
    expect(find.byType(EditorScreen, skipOffstage: false), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Scan Document'), findsOneWidget);
    await tester.tap(find.text('Scan Document'));
    await settleCamera(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Scan Document'), findsOneWidget);
    expect(find.text('Discard captured pages?'), findsNothing);
  });

  testWidgets(
    'floating Scan is centered and returns to Documents or Settings',
    (tester) async {
      await launch(tester, theme: ThemeMode.dark);
      final scan = find.byType(FloatingActionButton);
      expect(
        tester.getCenter(scan).dx,
        closeTo(
          tester.view.physicalSize.width / tester.view.devicePixelRatio / 2,
          1,
        ),
      );
      expect(Theme.of(tester.element(scan)).brightness, Brightness.dark);
      final button = tester.widget<FloatingActionButton>(scan);
      expect(button.backgroundColor, Colors.white);
      expect(button.foregroundColor, const Color(0xff0a0a0a));
      expect(
        find.descendant(
          of: scan,
          matching: find.byIcon(Icons.camera_alt_outlined),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Documents'));
      await tester.pumpAndSettle();
      await tester.tap(scan);
      await settleCamera(tester);
      expect(find.byType(CameraScreen), findsOneWidget);
      expect(scan.hitTestable(), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Your library is empty'), findsOneWidget);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(scan);
      await settleCamera(tester);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Document filter'), findsOneWidget);
    },
  );

  testWidgets(
    'five even navigation slots and Remove BG workspace in light theme',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      addTearDown(tester.view.reset);
      await launch(tester);
      final dock = find.byType(BottomAppBar);
      final button = find.byType(FloatingActionButton);
      for (final (index, label) in [
        'Home',
        'Documents',
        'Scan',
        'Remove BG',
        'Settings',
      ].indexed) {
        final item = find.descendant(of: dock, matching: find.text(label));
        expect(tester.getCenter(item).dx, closeTo((index + .5) * 72, 1));
      }
      expect(
        tester.getCenter(button).dy,
        lessThan(tester.getTopLeft(dock).dy + 1),
      );
      final fab = tester.widget<FloatingActionButton>(button);
      expect(fab.backgroundColor, const Color(0xff0a0a0a));
      expect(fab.foregroundColor, Colors.white);
      await tester.tap(find.text('Remove BG'));
      await tester.pumpAndSettle();
      expect(find.text('Choose image'), findsOneWidget);
      final choose = tester.getCenter(
        find.widgetWithText(FilledButton, 'Choose image'),
      );
      expect(choose.dx, closeTo(180, 1));
      expect(choose.dy, inInclusiveRange(280, 410));
      expect(find.text('Export image'), findsNothing);
      await tester.tap(button);
      await settleCamera(tester);
      expect(find.byType(CameraScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Remove BG'), findsOneWidget);
    },
  );

  testWidgets('picker cancel and failure keep Home and serialize rapid taps', (
    tester,
  ) async {
    var calls = 0;
    final result = Completer<List<XFile>>();
    await launch(
      tester,
      pick: (_) {
        calls++;
        if (calls == 1) return result.future;
        throw PlatformException(code: 'picker_failure');
      },
    );
    final import = find.text('Import Images');
    await tester.tap(import);
    await tester.tap(import);
    expect(calls, 1);
    result.complete([]);
    await tester.pumpAndSettle();
    expect(import, findsOneWidget);
    expect(find.byType(EditorScreen, skipOffstage: false), findsNothing);
    await tester.tap(import);
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.textContaining('Could not open the image source'),
      findsOneWidget,
    );
    expect(find.byType(EditorScreen, skipOffstage: false), findsNothing);
  });

  testWidgets(
    'only readable imports open the editor and canceling acquisition preserves its edits',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync('scanflow-nav-');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => temp.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        for (var retry = 0; await temp.exists(); retry++) {
          try {
            await temp.delete(recursive: true);
          } on FileSystemException catch (error) {
            if (retry == 10 ||
                !const [2, 3, 32].contains(error.osError?.errorCode)) {
              rethrow;
            }
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }
      });
      final file = File('${temp.path}/page.png');
      final paper = img.Image(width: 92, height: 128);
      img.fill(paper, color: img.ColorRgb8(247, 245, 238));
      file.writeAsBytesSync(img.encodePng(paper));
      final unreadable = File('${temp.path}/broken.png')
        ..writeAsStringSync('not an image');
      var imported = 0;
      await launch(
        tester,
        pick: (single) async {
          if (single) return [];
          return switch (imported++) {
            0 => [XFile(unreadable.path)],
            1 => [XFile(file.path)],
            _ => [],
          };
        },
      );
      Future<void> waitFor(Finder target) async {
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 25));
          if (target.evaluate().isNotEmpty) return;
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        expect(target, findsWidgets);
      }

      await tester.runAsync(() async {
        await tester.tap(find.text('Import Images'));
        await waitFor(find.textContaining('Could not import 1 image'));
        expect(find.byType(EditorScreen, skipOffstage: false), findsNothing);
        final importButton = find.ancestor(
          of: find.text('Import Images'),
          matching: find.byWidgetPredicate(
            (widget) => widget is OutlinedButton && widget.onPressed != null,
          ),
        );
        await waitFor(importButton);
        await tester.tap(importButton);
        expect(imported, 2);
        await waitFor(find.text('Apply crop'));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('Apply crop'));
        await waitFor(find.text('Grayscale'));
        await tester.tap(find.text('Grayscale'));
        await tester.pump();
        final viewport = find.byType(DocumentViewport);
        final wave = find.byType(PreviewWaveform);
        final alignment = tester.widget<Align>(
          find.ancestor(of: wave, matching: find.byType(Align)).first,
        );
        expect(alignment.alignment, Alignment.center);
        final viewer = tester.widget<InteractiveViewer>(
          find.descendant(
            of: viewport,
            matching: find.byType(InteractiveViewer),
          ),
        );
        viewer.transformationController!.value = Matrix4.diagonal3Values(
          2,
          2,
          1,
        );
        final center = tester.getCenter(viewport);
        await tester.pump();
        expect(tester.getCenter(wave), center);
        await tester.tap(find.text('Add pages'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Import from gallery'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byTooltip('Replace page'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byTooltip('Retake page'));
        await settleCamera(tester);
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Page 1 of 1'), findsOneWidget);
        final gray = tester.widget<Semantics>(
          find
              .ancestor(
                of: find.text('Grayscale'),
                matching: find.byType(Semantics),
              )
              .evaluate()
              .map((element) => element.widget)
              .whereType<Semantics>()
              .where((widget) => widget.properties.selected != null)
              .map((widget) => find.byWidget(widget))
              .first,
        );
        expect(gray.properties.selected, isTrue);
        await tester.binding.handlePopRoute();
        await waitFor(find.text('Continue Unfinished Scan'));
        await tester.pump(const Duration(milliseconds: 450));
        await tester.tap(find.text('Unfinished scan'));
        await waitFor(find.text('Page 1 of 1'));
        expect(find.text('Apply crop'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 350));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
    },
  );
}
