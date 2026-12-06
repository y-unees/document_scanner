import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scanflow/features/document_library/file_screen.dart';
import 'package:scanflow/features/document_library/library_store.dart';
import 'package:scanflow/features/pdf_export/pdf_viewer.dart';

const files = MethodChannel('app.scanflow/files');
const printing = MethodChannel('net.nfet.printing');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late LibraryItem item;
  const prefix = '%PDF-1.7\n';

  setUp(() {
    final folder = Directory.systemTemp.createTempSync('scanflow-file-');
    item = LibraryItem(folder, 'Legacy.pdf', 'pdf', DateTime(2024), 1, 100);
  });

  tearDown(() {
    for (final channel in [files, printing]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    item.folder.deleteSync(recursive: true);
  });

  Widget screen({FileAction? action}) => ProviderScope(
    child: MaterialApp(
      home: FileScreen(item: item, initialAction: action),
    ),
  );

  testWidgets(
    'Checks once, blocks initial Print and offers protected file actions',
    (tester) async {
      final result = Completer<String>();
      var checks = 0;
      // fail() inside a handler would be caught by the screen, so count calls.
      var printCalls = 0;
      messenger.setMockMethodCallHandler(printing, (_) async => printCalls++);
      var saves = 0;
      messenger.setMockMethodCallHandler(files, (call) async {
        if (call.method == 'pdfAccess') {
          expect(call.arguments, {'path': item.file.path});
          checks++;
          return result.future;
        }
        expect(call.method, 'saveCopy');
        expect(call.arguments, {
          'path': item.file.path,
          'name': item.name,
          'mime': 'application/pdf',
        });
        saves++;
        return true;
      });
      item.file.writeAsStringSync(prefix);
      await tester.pumpWidget(screen(action: FileAction.print));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(PdfViewer), findsNothing);
      result.complete('protected');
      await tester.pumpAndSettle();
      expect(find.text('Password-protected PDF'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(find.byType(PdfViewer), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Share'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Save a copy'));
      await tester.pumpAndSettle();
      expect(saves, 1);
      await tester.tap(find.byTooltip('File actions'));
      await tester.pumpAndSettle();
      expect(find.text('Print'), findsNothing);
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(checks, 1);
      expect(printCalls, 0);
      expect(item.file.readAsStringSync(), prefix);
    },
  );

  testWidgets('A trailer with Encrypt keeps the PDF viewer closed', (
    tester,
  ) async {
    item.file.writeAsStringSync(
      '${prefix}xref\n0 0\ntrailer\n<< /Size 6 /Encrypt 5 0 R >>\n'
      'startxref\n${prefix.length}\n%%EOF\n',
    );
    messenger.setMockMethodCallHandler(files, (_) async => 'unknown');
    await tester.pumpWidget(screen());
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump();
        if (find.text('Password-protected PDF').evaluate().isNotEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
    });
    expect(find.text('Password-protected PDF'), findsOneWidget);
    expect(find.byType(PdfViewer), findsNothing);
  });

  testWidgets('An unreadable PDF offers no preview or Print', (tester) async {
    item.file.writeAsStringSync('${prefix}damaged');
    var printCalls = 0;
    messenger.setMockMethodCallHandler(printing, (_) async => printCalls++);
    messenger.setMockMethodCallHandler(files, (_) async => 'unknown');
    await tester.pumpWidget(screen(action: FileAction.print));
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump();
        if (find.text('Preview unavailable').evaluate().isNotEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
    });
    expect(find.text('Preview unavailable'), findsOneWidget);
    expect(find.byType(PdfViewer), findsNothing);
    await tester.tap(find.byTooltip('File actions'));
    await tester.pumpAndSettle();
    expect(find.text('Print'), findsNothing);
    expect(find.text('Save a copy'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(printCalls, 0);
    expect(item.file.readAsStringSync(), '${prefix}damaged');
  });

  testWidgets(
    'A PDF raster failure shows a friendly preview message',
    (tester) async {
      item.file.writeAsStringSync(prefix);
      const details = 'PlatformException(renderPdf, internal renderer details)';
      messenger.setMockMethodCallHandler(files, (_) async => 'readable');
      messenger.setMockMethodCallHandler(printing, (call) async {
        expect(call.method, 'rasterPdf');
        await binding.defaultBinaryMessenger.handlePlatformMessage(
          printing.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('onPageRasterEnd', {
              'job': call.arguments['job'],
              'error': details,
            }),
          ),
          (_) {},
        );
        return null;
      });
      await tester.pumpWidget(screen());
      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 100; attempt++) {
          await tester.pump();
          if (find.text('Preview unavailable').evaluate().isNotEmpty) return;
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
      });
      expect(find.byType(PdfViewer), findsOneWidget);
      expect(find.text('Preview unavailable'), findsOneWidget);
      expect(find.textContaining('internal renderer details'), findsNothing);
      await tester.tap(find.byTooltip('File actions'));
      await tester.pumpAndSettle();
      expect(find.text('Print'), findsOneWidget);
    },
    skip: Platform.isAndroid,
  );
}
