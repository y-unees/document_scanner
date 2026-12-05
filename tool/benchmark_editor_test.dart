import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:camera/camera.dart' show XFile;
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/core/document_cleanup.dart';
import 'package:scanflow/core/image_processing.dart';
import 'package:scanflow/core/models.dart';
import 'package:scanflow/core/workspace.dart';
import 'package:scanflow/features/document_editor/document_viewport.dart';
import 'package:scanflow/features/document_editor/editor_screen.dart';
import 'package:scanflow/features/document_editor/preview_waveform.dart';
import 'package:scanflow/features/scanner/document_geometry.dart';
import 'package:scanflow/features/scanner/document_acquisition.dart';
import 'package:scanflow/features/settings/preferences.dart';

T _identity<T>(T value) => value;

class _BenchmarkPreferences extends PreferencesController {
  @override
  Future<Preferences> build() async =>
      const Preferences(filter: DocFilter.original);
}

Future<double> median(Future<dynamic> Function() run, {int samples = 9}) async {
  final times = <int>[];
  for (var i = 0; i < samples; i++) {
    final clock = Stopwatch()..start();
    await run();
    times.add(clock.elapsedMicroseconds);
  }
  times.sort();
  return times[times.length ~/ 2] / 1000;
}

void main() {
  testWidgets(
    'editor filter rebuilds and selection visibility in an eight-page session',
    (tester) async {
      final temporary = Directory.systemTemp.createTempSync(
        'scanflow-editor-trace-',
      );
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => temporary.path);
      final input = File('${temporary.path}/trace.png');
      final raster = img.Image(width: 120, height: 160);
      img.fill(raster, color: img.ColorRgb8(234, 210, 186));
      input.writeAsBytesSync(img.encodePng(raster));
      final session = (await tester.runAsync(() async {
        final workspace = await Workspace.create();
        final result = await preparePages(
          List.generate(8, (_) => XFile(input.path)),
          workspace,
          DocFilter.original,
        );
        return DocumentSession(workspace: workspace, pages: result.pages);
      }))!;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => EditorScreen(session: session),
          ),
          GoRoute(
            path: '/crop',
            builder: (context, state) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => context.pop(state.extra as ScanPage),
                  child: const Text('Confirm benchmark crop'),
                ),
              ),
            ),
          ),
        ],
      );
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        router.dispose();
        messenger.setMockMethodCallHandler(channel, null);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        temporary.deleteSync(recursive: true);
      });

      Future<void> waitFor(Finder target) async {
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          if (target.evaluate().isNotEmpty) return;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(target, findsWidgets);
      }

      await tester.runAsync(() async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              preferencesProvider.overrideWith(_BenchmarkPreferences.new),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        for (var i = 0; i < 8; i++) {
          final cropButton = find.text('Confirm benchmark crop');
          await waitFor(cropButton);
          await tester.pump(const Duration(milliseconds: 340));
          await tester.tap(cropButton);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        }
        await waitFor(find.bySemanticsLabel('Processed page 1'));
        await tester.pump(const Duration(milliseconds: 300));
        final counts = <String, int>{};
        final previous = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (element, _) {
          final widget = element.widget;
          final name = switch (widget) {
            EditorScreen() => 'editor',
            DocumentViewport() => 'viewport',
            PreviewWaveform() => 'waveform',
            FutureBuilder() => 'future builders',
            _ => null,
          };
          if (name != null) {
            counts.update(name, (count) => count + 1, ifAbsent: () => 1);
          }
        };
        try {
          await tester.tap(find.text('Grayscale'));
          await tester.pump();
          final preview = find.byWidgetPredicate(
            (widget) =>
                widget is Image && widget.semanticLabel == 'Processed page 1',
          );
          final first =
              (tester.widget<Image>(preview).image as MemoryImage).bytes;
          for (var i = 0; i < 100; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 15));
            await tester.pump(const Duration(milliseconds: 16));
            if (!identical(
              first,
              (tester.widget<Image>(preview).image as MemoryImage).bytes,
            )) {
              break;
            }
          }
          expect(
            identical(
              first,
              (tester.widget<Image>(preview).image as MemoryImage).bytes,
            ),
            isFalse,
          );
        } finally {
          debugOnRebuildDirtyWidget = previous;
        }
        stdout.writeln(
          'Dirty rebuilds while switching Original to Grayscale: $counts',
        );
        for (var i = 1; i <= 7; i++) {
          await tester.dragFrom(
            tester.getCenter(find.byType(DocumentViewport).last),
            const Offset(-105, 0),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 240));
          expect(find.text('Page ${i + 1} of 8'), findsOneWidget);
        }
        final strip = tester.widget<ReorderableListView>(
          find.byType(ReorderableListView),
        );
        await tester.pump(const Duration(milliseconds: 240));
        expect(strip.scrollController!.position.pixels, greaterThan(100));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 350));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
    },
  );

  test('editor and cleanup timings on the document fixtures', () async {
    final directory = await Directory.systemTemp.createTemp('scanflow-bench-');
    addTearDown(() => directory.delete(recursive: true));
    const crop = [
      Offset(.13, .09),
      Offset(.89, .12),
      Offset(.84, .92),
      Offset(.10, .87),
    ];
    final source = Directory(
      'test/fixtures/document_detection',
    ).listSync().firstWhere((file) => file.path.contains('6f4c7ba'));
    final thumb = '${directory.path}/thumbnail.jpg';
    await prepareDocument(source.path, thumb);
    final page = ScanPage(source.path, thumb, crop, DocFilter.shadow);
    final fromJpeg = img.decodeJpg(File(thumb).readAsBytesSync())!;
    final rectified = rectify(fromJpeg, crop);
    final render = renderDocument(page, editorPreviewEdge, preview: true);
    final worker = DocumentPreviewWorker();
    addTearDown(worker.close);
    final first = await median(() => worker.render(page), samples: 1);
    final times = <String, double>{};
    times['isolate round trip'] = await median(
      () => compute(_identity<int>, 1),
    );
    times['file read and JPEG decode'] = await median(
      () async => img.decodeJpg(File(thumb).readAsBytesSync()),
    );
    times['perspective correction'] = await median(
      () async => rectify(fromJpeg, crop),
    );
    times['JPEG preview encode'] = await median(
      () async => img.encodeJpg(render, quality: 84),
    );
    times['first worker preview'] = first;
    for (final filter in DocFilter.values) {
      final selected = page.edit(filter: filter);
      times['cold ${filter.name}'] = await median(
        () => documentPreview(selected),
      );
      times['worker ${filter.name}'] = await median(
        () => worker.render(selected),
      );
    }
    times['cold complete carousel thumbnails'] = await median(
      () => filterPreviews(page),
    );
    times['worker complete carousel thumbnails'] = await median(
      () => worker.thumbnails(page),
    );
    times['worker two-tile thumbnail batch'] = await median(
      () => worker.thumbnails(
        page,
        filters: [DocFilter.cleanPaper, DocFilter.whiteboard],
      ),
    );
    final encoded = await Future.wait(
      DocFilter.values.map(
        (filter) => worker.render(page.edit(filter: filter)),
      ),
    );
    final previews = encoded.fold<int>(
      0,
      (total, bytes) => total + bytes.length,
    );
    final thumbs = (await worker.thumbnails(
      page,
    )).values.fold<int>(0, (total, bytes) => total + bytes.length);
    stdout.writeln('Milliseconds (medians of nine unless indicated): $times');
    stdout.writeln(
      'Resident payload estimate: ${rectified.width}x${rectified.height} RGB base '
      '${rectified.width * rectified.height * 3} B; all main JPEGs $previews B; carousel $thumbs B',
    );
    expect(encoded, hasLength(DocFilter.values.length));

    for (final (caseName, center, radius, reach) in const [
      ('plain-paper-spot', Offset(.32, .28), .023, 0.0),
      ('notebook-occluded-print', Offset(.63, .58), .067, .032),
      ('real-finger-at-margin', Offset(.958, .57), .047, .085),
    ]) {
      final artifactRoot = '.dart_tool/scanflow13-qa/cleanup/$caseName';
      final input = File('$artifactRoot-input.png');
      if (!input.existsSync()) continue;
      final fixture = img.decodePng(input.readAsBytesSync())!;
      final selection = [
        CleanupStroke([
          center.translate(0, -reach),
          center.translate(0, reach),
        ], radius),
      ];
      final watch = Stopwatch()..start();
      try {
        final plan = planCleanup(fixture, selection)!;
        final planning = watch.elapsedMicroseconds / 1000;
        final after = img.Image.from(fixture);
        applyCleanup(after, plan);
        final oldMask = img.decodePng(
          File('$artifactRoot-mask.png').readAsBytesSync(),
        )!;
        var missing = 0, selected = 0, changedOutside = 0;
        for (final pixel in after) {
          final offset = pixel.y * after.width + pixel.x;
          if (oldMask.getPixel(pixel.x, pixel.y).r > 0) {
            selected++;
            if (plan.labels[offset] == 0) missing++;
          }
          final before = fixture.getPixel(pixel.x, pixel.y);
          if (plan.labels[offset] == 0 &&
              (before.r != pixel.r ||
                  before.g != pixel.g ||
                  before.b != pixel.b)) {
            changedOutside++;
          }
        }
        final path = '.dart_tool/scanflow13-qa/cleanup/$caseName-guarded.png';
        File(path).writeAsBytesSync(Uint8List.fromList(img.encodePng(after)));
        stdout.writeln(
          '$caseName guarded fill: ${planning.toStringAsFixed(2)} ms, '
          '$missing/$selected reference mask pixels outside brush, '
          '$changedOutside unselected pixels changed',
        );
        expect(changedOutside, 0);
      } on FormatException catch (error) {
        stdout.writeln(
          '$caseName guarded fill declined in ${watch.elapsedMicroseconds / 1000} ms: ${error.message}',
        );
      }
    }
  });
}
