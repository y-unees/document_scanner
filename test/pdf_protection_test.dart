import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scanflow/features/pdf_protection/pdf_protection.dart';

const _channel = MethodChannel('app.scanflow/protection');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory fixtures;

  setUp(() async {
    fixtures = await Directory.systemTemp.createTemp('scanflow-protection-');
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(_channel, null);
    await fixtures.delete(recursive: true);
  });

  Future<String> fixture(String crossReference, {String body = ''}) async {
    final prefix = '%PDF-1.7\n$body';
    final file = File('${fixtures.path}/fixture.pdf');
    await file.writeAsString(
      '$prefix$crossReference\nstartxref\n${prefix.length}\n%%EOF\n',
    );
    return file.path;
  }

  const encryptedTrailer = 'xref\n0 0\ntrailer\n<< /Size 6 /Encrypt 5 0 R >>';
  const ordinaryTrailer = 'xref\n0 0\ntrailer\n<< /Size 6 >>';

  test(
    'Android inspects with an empty password and trusts native results',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final path = await fixture(encryptedTrailer);
      var status = -1;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        expect(call.method, 'inspect');
        expect(call.arguments, {'path': path, 'current': Uint8List(0)});
        return status;
      });

      expect(await isPasswordProtectedPdf(path), isTrue);
      for (final code in [0, 2]) {
        status = code;
        expect(await isPasswordProtectedPdf(path), isFalse);
      }
    },
  );

  test('Android failures fall back to the trailer byte check', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final path = await fixture(encryptedTrailer);

    expect(await isPasswordProtectedPdf(path), isTrue);
    messenger.setMockMethodCallHandler(_channel, (_) async => -2);
    expect(await isPasswordProtectedPdf(path), isTrue);
    messenger.setMockMethodCallHandler(_channel, (_) async {
      throw PlatformException(code: 'pdf');
    });
    expect(await isPasswordProtectedPdf(path), isTrue);
    final ordinary = await fixture(ordinaryTrailer);
    expect(await isPasswordProtectedPdf(ordinary), isFalse);
  });

  test('Non-Android inspects the trailer and ignores page content', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    messenger.setMockMethodCallHandler(_channel, (_) async {
      fail('Non-Android should inspect the file directly');
    });

    expect(
      await isPasswordProtectedPdf(await fixture(encryptedTrailer)),
      isTrue,
    );
    final ordinary = await fixture(
      ordinaryTrailer,
      body:
          '4 0 obj\n<< /Length 14 >>\nstream\n/Encrypt 5 0 R\nendstream\nendobj\n',
    );
    expect(await isPasswordProtectedPdf(ordinary), isFalse);
    expect(
      await isPasswordProtectedPdf('${fixtures.path}/missing.pdf'),
      isFalse,
    );
  });

  test('Detects encryption in a cross-reference stream dictionary', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final encrypted = await fixture(
      '4 0 obj\n<< /Type /XRef /Encrypt 5 0 R /Length 0 >>\nstream\nendstream\nendobj',
    );
    expect(await isPasswordProtectedPdf(encrypted), isTrue);
    final ordinary = await fixture(
      '4 0 obj\n<< /Type /XRef /Length 14 >>\nstream\n/Encrypt 5 0 R\nendstream\nendobj',
    );
    expect(await isPasswordProtectedPdf(ordinary), isFalse);
  });
}
