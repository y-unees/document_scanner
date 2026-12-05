import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/core/models.dart';
import 'package:scanflow/features/ocr/ocr_screen.dart';
import 'package:scanflow/features/ocr/ocr_service.dart';

const _ocr = MethodChannel('app.scanflow/ocr');
const _path = MethodChannel('plugins.flutter.io/path_provider');

const _payload = {
  'width': 240,
  'height': 160,
  'text': ' ScanFlow नेपाली\n',
  'words': [
    {
      'text': 'ScanFlow',
      'box': [10, 20, 91, 49],
      'block': 0,
      'line': 0,
      'confidence': 98,
    },
    {
      'text': 'नेपाली',
      'box': [100, 20, 300, 49],
      'block': 0,
      'line': 0,
    },
    {
      'text': 'invalid',
      'box': [120, 70, 100, 70],
      'block': 0,
      'line': 1,
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test(
    'OCR preserves normalized geometry, reading order, Unicode and actual confidence',
    () {
      final page = OcrPage.fromNative(_payload);
      expect(page.text, 'ScanFlow नेपाली');
      expect(page.words.map((word) => word.text), ['ScanFlow', 'नेपाली']);
      expect(page.words.last.box, const Rect.fromLTRB(100, 20, 240, 49));
      expect(page.words.first.confidence, 98);
      expect(page.words.last.confidence, isNull);
      expect(
        combineOcrPages([page, const OcrPage(240, 160, '', [])]),
        '--- Page 1 ---\nScanFlow नेपाली\n\n--- Page 2 ---',
      );
      expect(combineOcrPages([const OcrPage(240, 160, '', [])]), '');
      expect(
        () => OcrPage.fromNative({..._payload, 'width': 0}),
        throwsFormatException,
      );
    },
  );

  test(
    'OCR reuses matching results and processes a rotated page and a different script separately',
    () async {
      final temp = await Directory.systemTemp.createTemp('scanflow-ocr-');
      addTearDown(() async {
        messenger.setMockMethodCallHandler(_path, null);
        messenger.setMockMethodCallHandler(_ocr, null);
        await temp.delete(recursive: true);
      });
      messenger.setMockMethodCallHandler(_path, (_) async => temp.path);
      final source = File('${temp.path}/fixture.jpg');
      await source.writeAsBytes(
        img.encodeJpg(img.Image(width: 48, height: 24)),
      );
      final sizes = <(int, int, String)>[];
      messenger.setMockMethodCallHandler(_ocr, (call) async {
        expect(call.method, 'recognize');
        final raster = img.decodePng(
          await File(call.arguments['path'] as String).readAsBytes(),
        )!;
        sizes.add((
          raster.width,
          raster.height,
          call.arguments['language'] as String,
        ));
        return _payload;
      });
      final service = OcrService();
      final page = ScanPage(
        source.path,
        source.path,
        fullCrop,
        DocFilter.original,
      );
      Future<OcrPage> read(ScanPage page, OcrLanguage language) => service
          .recognize((path: source.path, page: page), language, OcrJob());
      await read(page, OcrLanguage.english);
      await read(page, OcrLanguage.english);
      await read(page.edit(turns: 1), OcrLanguage.english);
      await read(page, OcrLanguage.mixed);
      expect(sizes, [(48, 24, 'eng'), (24, 48, 'eng'), (48, 24, 'nep+eng')]);
    },
  );

  testWidgets(
    'OCR language selection, editable Unicode result and copy use the selected text',
    (tester) async {
      final service = _TestOcr();
      final copies = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copies.add(call.arguments['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await _launch(tester, service);
      await tester.tap(find.byType(DropdownButton<OcrLanguage>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nepali + English').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recognize text'));
      await tester.pump();
      expect(find.text('Recognizing page 1 of 1'), findsOneWidget);
      expect(service.language, OcrLanguage.mixed);
      service.response.complete(OcrPage.fromNative(_payload));
      await tester.pumpAndSettle();
      final editor = find.byType(TextField);
      expect(
        tester.widget<TextField>(editor).controller!.text,
        'ScanFlow नेपाली',
      );
      await tester.enterText(editor, 'सम्पादन गरिएको पाठ');
      await tester.ensureVisible(find.byTooltip('Copy text'));
      await tester.tap(find.byTooltip('Copy text'));
      await tester.pumpAndSettle();
      expect(copies, ['सम्पादन गरिएको पाठ']);
    },
  );

  testWidgets(
    'Cancelling OCR keeps late recognition results out of the editor',
    (tester) async {
      final service = _TestOcr();
      await _launch(tester, service);
      await tester.tap(find.text('Recognize text'));
      await tester.pump();
      await tester.tap(find.text('Cancel recognition'));
      await tester.pump();
      expect(service.job!.cancelled, isTrue);
      expect(find.text('Cancelling…'), findsOneWidget);
      service.response.complete(OcrPage.fromNative(_payload));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Recognize text'), findsOneWidget);
    },
  );
}

Future<void> _launch(WidgetTester tester, OcrService service) =>
    tester.pumpWidget(
      ProviderScope(
        overrides: [ocrServiceProvider.overrideWithValue(service)],
        child: MaterialApp(
          home: OcrScreen(
            pages: [
              ScanPage(
                'fixture.jpg',
                'fixture.jpg',
                fullCrop,
                DocFilter.original,
              ),
            ],
          ),
        ),
      ),
    );

class _TestOcr extends OcrService {
  final response = Completer<OcrPage>();
  OcrLanguage? language;
  OcrJob? job;

  @override
  Future<OcrPage> recognize(OcrInput input, OcrLanguage language, OcrJob job) {
    this.language = language;
    this.job = job;
    return response.future;
  }
}
