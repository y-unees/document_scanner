import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scanflow/core/models.dart';
import 'package:scanflow/features/pdf_export/export_screen.dart';
import 'package:scanflow/features/pdf_protection/pdf_protection.dart';
import 'package:scanflow/features/pdf_protection/protect_pdf_screen.dart';
import 'package:scanflow/features/settings/preferences.dart';

const _channel = MethodChannel('app.scanflow/protection');
const _paths = MethodChannel('plugins.flutter.io/path_provider');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test(
    'Opening a protected PDF checks its password without requesting an output file',
    () async {
      var status = 2;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        expect(call.method, 'inspect');
        expect(call.arguments['path'], 'fixture.pdf');
        expect(call.arguments.containsKey('destination'), isFalse);
        expect(
          utf8.decode(call.arguments['current'] as List<int>),
          'fixture-reader',
        );
        return status;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
      expect(await openPdfWithPassword('fixture.pdf', 'fixture-reader'), 2);
      status = -1;
      await expectLater(
        openPdfWithPassword('fixture.pdf', 'fixture-reader'),
        throwsA(
          isA<PdfProtectionException>().having(
            (error) => error.failure,
            'failure',
            PdfProtectionFailure.incorrect,
          ),
        ),
      );
    },
  );

  test(
    'PDF passwords validate confirmation, null characters and UTF-8 length',
    () {
      expect(pdfPasswordError('', ''), 'Enter a PDF password.');
      expect(pdfPasswordError('test-a', 'test-b'), 'Passwords do not match.');
      expect(pdfPasswordError('नेपाली परीक्षण', 'नेपाली परीक्षण'), isNull);
      expect(pdfPasswordError('a\u0000b', 'a\u0000b'), isNotNull);
      final long = List.filled(43, 'न').join();
      expect(pdfPasswordError(long, long), isNotNull);
    },
  );

  test(
    'PDF bridge sends UTF-8 credentials and maps password, owner and signature refusals',
    () async {
      var status = 0;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        expect(call.method, 'transform');
        expect(utf8.decode(call.arguments['desired'] as List<int>), 'नेपाली');
        expect(call.arguments['path'], 'source.pdf');
        expect(call.arguments['destination'], 'result.pdf');
        return status;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
      Future<void> run() =>
          changePdfProtection('source.pdf', 'result.pdf', password: 'नेपाली');
      await run();
      for (final (code, failure) in [
        (1, PdfProtectionFailure.incorrect),
        (2, PdfProtectionFailure.owner),
        (3, PdfProtectionFailure.signed),
      ]) {
        status = code;
        await expectLater(
          run(),
          throwsA(
            isA<PdfProtectionException>().having(
              (error) => error.failure,
              'failure',
              failure,
            ),
          ),
        );
      }
    },
  );

  testWidgets(
    'Export PDF exposes masked password fields and rejects a mismatched confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1140);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [preferencesProvider.overrideWith(_Defaults.new)],
          child: MaterialApp(
            home: ExportScreen(
              request: PdfExportRequest([
                ScanPage(
                  'fixture.jpg',
                  'fixture.jpg',
                  fullCrop,
                  DocFilter.original,
                ),
              ], null),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Password protection'));
      await tester.pumpAndSettle();
      final input = find.widgetWithText(TextField, 'PDF password');
      expect(tester.widget<TextField>(input).obscureText, isTrue);
      await tester.tap(find.byTooltip('Show pdf password'));
      await tester.pump();
      expect(tester.widget<TextField>(input).obscureText, isFalse);
      await tester.enterText(input, 'synthetic-owner');
      await tester.enterText(
        find.widgetWithText(TextField, 'Confirm password'),
        'wrong-confirmation',
      );
      final build = find.text('Preview PDF');
      await tester.ensureVisible(build);
      await tester.tap(build);
      await tester.pumpAndSettle();
      expect(find.text('Passwords do not match.'), findsOneWidget);
      expect(find.text('Searchable text'), findsOneWidget);
    },
  );

  testWidgets(
    'Cancelling the signature warning leaves the original and clears the password',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'scanflow-protection-',
      );
      final retained = File('${directory.path}/original.pdf')
        ..writeAsStringSync('fixture data');
      var transformations = 0;
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      messenger.setMockMethodCallHandler(_paths, (_) async => directory.path);
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'choose') {
          await retained.copy(call.arguments['path'] as String);
          return 'Signed fixture.pdf';
        }
        transformations++;
        expect(call.arguments['signed'], isFalse);
        return 3;
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(_paths, null);
        messenger.setMockMethodCallHandler(_channel, null);
        final deadline = Stopwatch()..start();
        while (await directory.exists()) {
          try {
            await directory.delete(recursive: true);
          } on FileSystemException catch (error) {
            if (deadline.elapsed > const Duration(seconds: 2) ||
                !const [2, 3, 32].contains(error.osError?.errorCode)) {
              rethrow;
            }
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        }
      });
      await tester.pumpWidget(const MaterialApp(home: ProtectPdfScreen()));
      await tester.runAsync(() async {
        await tester.tap(find.text('Choose PDF'));
        await _wait(tester, find.text('Signed fixture.pdf'));
        for (final label in ['New password', 'Confirm password']) {
          await tester.enterText(
            find.widgetWithText(TextField, label),
            'synthetic-owner',
          );
        }
        await tester.tap(find.text('Protect copy'));
        await _wait(tester, find.text('PDF contains digital signatures'));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text('Cancel'));
        await _wait(
          tester,
          find.byWidgetPredicate(
            (widget) =>
                widget is TextField &&
                widget.decoration?.labelText == 'New password' &&
                widget.controller?.text.isEmpty == true,
          ),
        );
        expect(transformations, 1);
        expect(find.text('Save PDF copy'), findsNothing);
        expect(
          tester
              .widget<TextField>(find.widgetWithText(TextField, 'New password'))
              .controller!
              .text,
          isEmpty,
        );
        expect(await retained.readAsString(), 'fixture data');
        await tester.pumpWidget(const SizedBox.shrink());
      });
    },
  );
}

Future<void> _wait(WidgetTester tester, Finder target) async {
  final deadline = Stopwatch()..start();
  while (deadline.elapsed < const Duration(seconds: 4)) {
    await tester.pump(const Duration(milliseconds: 35));
    if (target.evaluate().isNotEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(target, findsWidgets);
}

class _Defaults extends PreferencesController {
  @override
  Future<Preferences> build() async => const Preferences();
}
