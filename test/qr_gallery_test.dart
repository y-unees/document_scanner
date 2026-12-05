import 'dart:async';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scanflow/features/qr/qr_scanner_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'A pending QR gallery pick is marked and consumed once on recovery',
    () async {
      SharedPreferences.setMockInitialValues({});
      final pending = Completer<XFile?>();
      final opened = Completer<void>();
      final pick = pickQrGalleryImage(() {
        opened.complete();
        return pending.future;
      });
      await opened.future;
      expect(await takePendingQrGalleryPick(), isTrue);
      expect(await takePendingQrGalleryPick(), isFalse);
      pending.complete(null);
      await pick;
    },
  );

  test(
    'A failed QR pick clears its marker before the next document pick',
    () async {
      SharedPreferences.setMockInitialValues({});
      await expectLater(
        pickQrGalleryImage(() async => throw StateError('Picker failed')),
        throwsStateError,
      );
      expect(await takePendingQrGalleryPick(), isFalse);
    },
  );

  testWidgets('A recovered QR image opens the Wi-Fi result sheet', (
    tester,
  ) async {
    const qr = MethodChannel('app.scanflow/qr');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(qr, (call) async {
      expect(call.method, 'image');
      expect(call.arguments, {'path': 'recovered.png'});
      return 'WIFI:T:WEP;S:Legacy network;P:legacy123;;';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(qr, null));
    await tester.pumpWidget(
      MaterialApp(
        home: QrScannerScreen(recoveredImage: XFile('recovered.png')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Wi-Fi network'), findsOneWidget);
    expect(find.text('Legacy network'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
