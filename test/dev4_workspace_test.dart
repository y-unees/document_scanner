import 'dart:async';
import 'dart:io';

// Use the platform interface published with the existing camera plugin.
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/core/design.dart';
import 'package:scanflow/features/document_editor/draft_store.dart';
import 'package:scanflow/features/qr/qr_payload.dart';
import 'package:scanflow/features/qr/qr_result_sheet.dart';
import 'package:scanflow/features/qr/qr_scanner_screen.dart';
import 'package:scanflow/features/remove_background/background_toolbar.dart';
import 'package:scanflow/features/scanner/camera_screen.dart';

const _qr = MethodChannel('app.scanflow/qr');

Future<void> _settle(WidgetTester tester) => tester.pumpAndSettle(
  const Duration(milliseconds: 25),
  EnginePhase.sendSemanticsUpdate,
  const Duration(seconds: 2),
);

void _mockQr(Future<Object?> Function(MethodCall) handler) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_qr, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(_qr, null));
}

Future<void> _showResult(
  WidgetTester tester,
  String raw,
  Brightness brightness,
) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ScanDesign.theme(brightness),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => QrResultSheet(payload: QrPayload.parse(raw)),
            ),
            child: const Text('Preview result'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Preview result'));
  await _settle(tester);
}

void main() {
  testWidgets(
    'Camera shutter publishes the original before Done and keeps it after route disposal',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync('scanflow-shutter-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final source = File('${temp.path}/camera.jpg');
      final jpg = img.encodeJpg(img.Image(width: 8, height: 12));
      source.writeAsBytesSync(jpg);
      final platform = _TestCamera(picture: source.path);
      final original = CameraPlatform.instance;
      CameraPlatform.instance = platform;
      addTearDown(() => CameraPlatform.instance = original);
      final root = Directory('${temp.path}/private');
      final capture = DraftStore(root).startCapture();
      await tester.pumpWidget(
        MaterialApp(home: CameraScreen(capture: Future.value(capture))),
      );
      await _settle(tester);
      await tester.runAsync(() async {
        await tester.tap(find.byIcon(Icons.camera_alt_outlined));
        final deadline = Stopwatch()..start();
        while (deadline.elapsed < const Duration(seconds: 4)) {
          await tester.pump(const Duration(milliseconds: 20));
          if (find.text('1 page').evaluate().isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      expect(find.text('1 page'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        final fresh = DraftStore(root);
        expect((await fresh.list()).single.unreviewed, isTrue);
        final recovered = (await fresh.recoverCaptures(capture.id!))!.single;
        expect(await recovered.readAsBytes(), orderedEquals(jpg));
        expect(await source.exists(), isFalse);
      });
    },
  );

  testWidgets(
    'dev.4 background tools show only the selected controls and accessible icons',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var tool = BackgroundTool.move;
        var backdrop = BackdropOption.transparent;
        var feather = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: ScanDesign.theme(Brightness.dark),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, update) => BackgroundToolbar(
                  tool: tool,
                  brush: .055,
                  feather: feather,
                  backdrop: backdrop,
                  onTool: (value) => update(() => tool = value),
                  onBrush: (_) {},
                  onFeather: (value) => update(() => feather = value),
                  onBackdrop: (value) => update(() => backdrop = value),
                ),
              ),
            ),
          ),
        );
        expect(find.byType(Slider), findsNothing);
        expect(find.text('Edge feathering'), findsNothing);
        for (final label in ['Remove', 'Restore']) {
          await tester.tap(find.byTooltip(label));
          await _settle(tester);
          expect(
            tester
                .widget<IconButton>(
                  find.byWidgetPredicate(
                    (widget) => widget is IconButton && widget.tooltip == label,
                  ),
                )
                .isSelected,
            isTrue,
          );
          expect(find.bySemanticsLabel('Brush size'), findsWidgets);
          expect(find.byType(Slider), findsOneWidget);
          expect(find.byTooltip('Transparent'), findsNothing);
        }
        await tester.tap(find.byTooltip('Refine'));
        await _settle(tester);
        expect(find.byType(Slider), findsNothing);
        expect(find.text('Edge feathering'), findsOneWidget);
        await tester.tap(find.byType(DropdownButton<int>));
        await _settle(tester);
        await tester.tap(find.text('High').last);
        await _settle(tester);
        expect(feather, 4);
        await tester.tap(find.byTooltip('Backdrop'));
        await _settle(tester);
        expect(find.text('Edge feathering'), findsNothing);
        for (final label in [
          'Transparent',
          'Solid color',
          'Custom image',
          'Blur original background',
        ]) {
          expect(find.byTooltip(label), findsOneWidget);
        }
        await tester.tap(find.byTooltip('Blur original background'));
        await _settle(tester);
        expect(backdrop, BackdropOption.blur);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'dev.4 dark Wi-Fi result reveals and copies an exact long password with inline controls',
    (tester) async {
      final password = 'A${List.filled(59, 'x').join()}?=';
      final calls = <MethodCall>[];
      _mockQr((call) async {
        calls.add(call);
        return null;
      });
      await _showResult(
        tester,
        'WIFI:T:WPA;S:ScanFlow QA;P:$password;;',
        Brightness.dark,
      );
      expect(find.text(password), findsNothing);
      expect(find.text('••••••••'), findsOneWidget);
      await tester.tap(find.byTooltip('Show password'));
      await _settle(tester);
      expect(find.text(password), findsOneWidget);
      await tester.tap(find.byTooltip('Copy password'));
      await _settle(tester);
      expect(calls.single.method, 'copy');
      expect(calls.single.arguments, {'value': password, 'sensitive': true});
      expect(find.text('Copied to clipboard.'), findsOneWidget);
      await tester.tap(find.byTooltip('Hide password'));
      await _settle(tester);
      expect(find.text(password), findsNothing);
      expect(find.text('Connect to Wi-Fi'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'dev.4 open Wi-Fi omits password fields and keeps the network copy action',
    (tester) async {
      await _showResult(tester, 'WIFI:T:nopass;S:Guest;;', Brightness.light);
      expect(find.text('Open'), findsOneWidget);
      expect(find.byTooltip('Copy network name'), findsOneWidget);
      expect(find.byTooltip('Copy password'), findsNothing);
      expect(find.byTooltip('Show password'), findsNothing);
    },
  );

  testWidgets(
    'dev.4 light website result wraps a long URL, copies it exactly and requires confirmation',
    (tester) async {
      final url = 'https://example.com/${List.filled(260, 'z').join()}';
      final calls = <MethodCall>[];
      _mockQr((call) async {
        calls.add(call);
        return null;
      });
      await _showResult(tester, url, Brightness.light);
      expect(find.text(url), findsOneWidget);
      expect(find.text('Open website'), findsOneWidget);
      expect(calls, isEmpty);
      await tester.tap(find.byTooltip('Copy URL'));
      await _settle(tester);
      expect(calls.single.arguments, {'value': url, 'sensitive': false});
      await tester.ensureVisible(find.text('Open website'));
      await tester.tap(find.text('Open website'));
      await _settle(tester);
      expect(find.text('Open website?'), findsOneWidget);
      expect(calls.map((call) => call.method), ['copy']);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'dev.4 scanner disposes the camera for results, quick backgrounding and route exit',
    (tester) async {
      final platform = _TestCamera();
      final original = CameraPlatform.instance;
      CameraPlatform.instance = platform;
      addTearDown(() {
        CameraPlatform.instance = original;
      });
      var decoded = 0;
      _mockQr((call) async {
        if (call.method == 'cameraPermission') return true;
        expect(call.method, 'frame');
        decoded++;
        return 'https://example.com/fixture';
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => const QrScannerScreen()),
                ),
                child: const Text('Start QR test'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Start QR test'));
      await _settle(tester);
      expect(platform.opened, 1);
      expect(platform.frames.hasListener, isTrue);
      platform.emitFrame();
      platform.emitFrame();
      for (
        var frame = 0;
        frame < 20 && find.byType(QrResultSheet).evaluate().isEmpty;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(decoded, 1);
      expect(platform.frames.hasListener, isFalse);
      expect(platform.disposed, 1);
      await _settle(tester);
      expect(find.byType(QrResultSheet), findsOneWidget);
      await tester.tap(find.byTooltip('Scan again'));
      await _settle(tester);
      expect(platform.opened, 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);
      expect(platform.disposed, 2);
      expect(platform.opened, 3);
      await tester.pageBack();
      await _settle(tester);
      expect(platform.disposed, 3);
      expect(platform.frames.hasListener, isFalse);
      expect(find.text('Start QR test'), findsOneWidget);
    },
  );
}

class _TestCamera extends CameraPlatform {
  _TestCamera({this.picture});

  final String? picture;
  int opened = 0;
  int disposed = 0;
  bool _hasStream = false;
  late StreamController<CameraImageData> frames;
  final _errors = <int, StreamController<CameraErrorEvent>>{};

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'QA camera',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 90,
    ),
  ];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription camera,
    MediaSettings settings,
  ) async => ++opened;

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        CameraInitializedEvent(
          cameraId,
          640,
          480,
          ExposureMode.auto,
          false,
          FocusMode.auto,
          false,
        ),
      );

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      (_errors[cameraId] = StreamController<CameraErrorEvent>()).stream;

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();

  @override
  bool supportsImageStreaming() => true;

  @override
  Stream<CameraImageData> onStreamedFrameAvailable(
    int cameraId, {
    CameraImageStreamOptions? options,
  }) {
    _hasStream = true;
    frames = StreamController<CameraImageData>(
      sync: true,
      onCancel: () async {},
    );
    return frames.stream;
  }

  @override
  Widget buildPreview(int cameraId) => const SizedBox.expand();

  @override
  Future<XFile> takePicture(int cameraId) async => XFile(picture!);

  @override
  Future<void> dispose(int cameraId) async {
    disposed++;
    if (_hasStream && !frames.isClosed) unawaited(frames.close());
    final errors = _errors.remove(cameraId)!;
    errors.add(CameraErrorEvent(cameraId, 'Test camera released'));
    unawaited(errors.close());
  }

  void emitFrame() => frames.add(
    CameraImageData(
      format: const CameraImageFormat(ImageFormatGroup.yuv420, raw: 35),
      width: 2,
      height: 2,
      planes: [CameraImagePlane(bytes: Uint8List(4), bytesPerRow: 2)],
    ),
  );
}
