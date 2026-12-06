import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scanflow/features/pdf_protection/pdf_protection.dart';

const _files = MethodChannel('app.scanflow/files');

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
    messenger.setMockMethodCallHandler(_files, null);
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

  test('Trusts readable and protected results from the renderer', () async {
    final path = await fixture(encryptedTrailer);
    var status = 'protected';
    messenger.setMockMethodCallHandler(_files, (call) async {
      expect(call.method, 'pdfAccess');
      expect(call.arguments, {'path': path});
      return status;
    });

    expect(await checkPdfAccess(path), PdfAccess.protected);
    // An empty user password opens the file, even with an Encrypt entry.
    status = 'readable';
    expect(await checkPdfAccess(path), PdfAccess.readable);
  });

  test('Renderer failures fall back to the encryption entry', () async {
    final encrypted = await fixture(encryptedTrailer);
    for (final failure in <Future<Object?> Function()>[
      () async => 'unknown',
      () async => throw PlatformException(code: 'file'),
    ]) {
      messenger.setMockMethodCallHandler(_files, (_) => failure());
      expect(await checkPdfAccess(encrypted), PdfAccess.protected);
    }

    // Without an Encrypt entry, a failed check is never treated as readable.
    final ordinary = await fixture(ordinaryTrailer);
    expect(await checkPdfAccess(ordinary), PdfAccess.unknown);
    final damaged = File('${fixtures.path}/damaged.pdf')
      ..writeAsBytesSync([0x25, 0x50, 0x44, 0x46, 0, 1, 2]);
    expect(await checkPdfAccess(damaged.path), PdfAccess.unknown);
    expect(
      await checkPdfAccess('${fixtures.path}/missing.pdf'),
      PdfAccess.unknown,
    );
  });

  test('Without the Android renderer, Android stays conservative', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final ordinary = await fixture(ordinaryTrailer);
    expect(await checkPdfAccess(ordinary), PdfAccess.unknown);
    expect(
      await checkPdfAccess(await fixture(encryptedTrailer)),
      PdfAccess.protected,
    );
  });

  test('Desktop development inspects the trailer, not page content', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(
      await checkPdfAccess(await fixture(encryptedTrailer)),
      PdfAccess.protected,
    );
    final ordinary = await fixture(
      ordinaryTrailer,
      body:
          '4 0 obj\n<< /Length 14 >>\nstream\n/Encrypt 5 0 R\nendstream\nendobj\n',
    );
    expect(await checkPdfAccess(ordinary), PdfAccess.readable);
  });

  test('Detects encryption in a cross-reference stream dictionary', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final encrypted = await fixture(
      '4 0 obj\n<< /Type /XRef /Encrypt 5 0 R /Length 0 >>\nstream\nendstream\nendobj',
    );
    expect(await checkPdfAccess(encrypted), PdfAccess.protected);
    final ordinary = await fixture(
      '4 0 obj\n<< /Type /XRef /Length 14 >>\nstream\n/Encrypt 5 0 R\nendstream\nendobj',
    );
    expect(await checkPdfAccess(ordinary), PdfAccess.readable);
  });
}
