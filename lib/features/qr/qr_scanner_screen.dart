import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/media_files.dart';
import '../../core/ui.dart';
import 'qr_payload.dart';
import 'qr_result_sheet.dart';

const _qr = MethodChannel('app.scanflow/qr');
const _permissionNotice =
    'Camera access is off. Allow it in Android settings or use Gallery.';

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({this.recoveredImage, super.key});
  final XFile? recoveredImage;

  @override
  State<QrScannerScreen> createState() => _QrScannerState();
}

const _pendingQrPick = 'pendingQrGalleryPick';

// The picker persists its lost result across Android process death. Persist its
// purpose too, so startup can route the recovered file back to the QR scanner.
Future<XFile?> pickQrGalleryImage(Future<XFile?> Function() pick) async {
  final store = await SharedPreferences.getInstance();
  await store.setBool(_pendingQrPick, true);
  try {
    return await pick();
  } finally {
    await store.remove(_pendingQrPick);
  }
}

Future<bool> takePendingQrGalleryPick() async {
  final store = await SharedPreferences.getInstance();
  if (store.getBool(_pendingQrPick) != true) return false;
  await store.remove(_pendingQrPick);
  return true;
}

class _QrScannerState extends State<QrScannerScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  final _gate = QrResultGate();
  Future<void> _cameraWork = Future.value();
  bool _foreground = true;
  bool _routeVisible = true;
  bool _galleryOpen = false;
  bool _decoding = false;
  bool _recoveryPending = false;
  bool _torch = false;
  String? _cameraError;
  int _generation = 0;
  final _clock = Stopwatch()..start();
  int _lastFrame = -300;

  bool get _needsCamera =>
      mounted &&
      _foreground &&
      _routeVisible &&
      !_recoveryPending &&
      !_galleryOpen &&
      !_gate.showing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (widget.recoveredImage case final image?) {
      _recoveryPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_fromGallery(recovered: image));
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeVisible = ModalRoute.isCurrentOf(context) ?? true;
    unawaited(_updateCamera());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    _foreground = foreground;
    unawaited(_updateCamera());
  }

  Future<void> _updateCamera() {
    final release = !_needsCamera;
    final generation = release ? ++_generation : _generation;
    _cameraWork = _cameraWork.then((_) async {
      // A foreground or route change cannot cancel an already queued release.
      if (release) {
        await _releaseCamera();
        return;
      }
      if (generation != _generation || !_needsCamera) return;
      if (_camera != null || _cameraError != null) return;
      CameraController? opening;
      try {
        final allowed = await _qr.invokeMethod<bool>('cameraPermission');
        if (!mounted) return;
        if (allowed != true) {
          setState(() => _cameraError = _permissionNotice);
          return;
        }
        if (generation != _generation || !_needsCamera) return;
        final cameras = await availableCameras();
        if (cameras.isEmpty) throw CameraException('NoCamera', null);
        final selected = cameras.firstWhere(
          (camera) => camera.lensDirection == CameraLensDirection.back,
          orElse: () => cameras.first,
        );
        if (generation != _generation || !_needsCamera) return;
        final camera = opening = CameraController(
          selected,
          ResolutionPreset.medium,
          enableAudio: false,
          imageFormatGroup: ImageFormatGroup.yuv420,
        );
        await camera.initialize();
        if (generation != _generation || !_needsCamera) return;
        // Stream callbacks use ownership as well as the session gate. A pending
        // frame from a released camera cannot publish a result.
        await camera.startImageStream((image) => _frame(camera, image));
        if (generation != _generation || !_needsCamera) return;
        _camera = camera;
        opening = null;
        setState(() {});
      } catch (error) {
        if (mounted && generation == _generation) {
          setState(
            () => _cameraError =
                error is CameraException &&
                    error.code.startsWith('CameraAccess')
                ? _permissionNotice
                : 'Camera unavailable. Try again or use Gallery.',
          );
        }
      } finally {
        if (opening != null) await _disposeCamera(opening);
      }
    });
    return _cameraWork;
  }

  Future<void> _releaseCamera() async {
    final camera = _camera;
    if (camera == null) return;
    _camera = null;
    _torch = false;
    if (mounted && _foreground) setState(() {});
    await _disposeCamera(camera);
  }

  Future<void> _disposeCamera(CameraController camera) async {
    try {
      if (camera.value.isStreamingImages) await camera.stopImageStream();
    } on CameraException {
      // Disposing still releases the camera after a stream stop failure.
    } finally {
      try {
        await camera.dispose();
      } on CameraException {
        // Android may already have released the camera on backgrounding.
      }
    }
  }

  Future<void> _frame(CameraController camera, CameraImage image) async {
    final now = _clock.elapsedMilliseconds;
    if (!_needsCamera ||
        !identical(_camera, camera) ||
        _decoding ||
        now - _lastFrame < 240 ||
        image.planes.isEmpty) {
      return;
    }
    _lastFrame = now;
    _decoding = true;
    String? raw;
    try {
      final y = image.planes.first;
      raw = await _qr.invokeMethod<String>('frame', {
        'bytes': y.bytes,
        'stride': y.bytesPerRow,
        'width': image.width,
        'height': image.height,
      });
    } on PlatformException {
      // A dropped frame can be retried on the next stream callback.
    } finally {
      _decoding = false;
    }
    if (raw != null && _needsCamera && identical(_camera, camera)) {
      await _show(raw);
    }
  }

  Future<void> _fromGallery({XFile? recovered}) async {
    if (_galleryOpen || _gate.showing) return;
    setState(() => _galleryOpen = true);
    _recoveryPending = false;
    try {
      await _updateCamera();
      if (!mounted) return;
      Future<XFile?> pick() => gallery.pickImage(source: ImageSource.gallery);
      final image =
          recovered ??
          await (Platform.isAndroid ? pickQrGalleryImage(pick) : pick());
      if (image == null) return;
      final String? raw;
      try {
        if (!mounted) return;
        raw = await _qr.invokeMethod<String>('image', {'path': image.path});
      } finally {
        await removePickerCache(image);
      }
      if (!mounted) return;
      if (raw == null) {
        message(context, 'No QR code found in this image.');
      } else {
        await _show(raw, fromGallery: true);
      }
    } catch (_) {
      if (mounted) message(context, 'Could not scan this image.');
    } finally {
      _galleryOpen = false;
      if (mounted) {
        setState(() {});
        unawaited(_updateCamera());
      }
    }
  }

  Future<void> _show(String raw, {bool fromGallery = false}) async {
    if (!_gate.accept(raw, DateTime.now(), fromGallery: fromGallery)) return;
    await _updateCamera();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => QrResultSheet(payload: QrPayload.parse(raw)),
    );
    if (!mounted) return;
    _gate.dismiss(DateTime.now());
    unawaited(_updateCamera());
  }

  Future<void> _toggleTorch() async {
    final camera = _camera;
    if (camera == null) return;
    try {
      final enabled = !_torch;
      await camera.setFlashMode(enabled ? FlashMode.torch : FlashMode.off);
      if (mounted && identical(_camera, camera)) {
        setState(() => _torch = enabled);
      }
    } on CameraException {
      if (mounted) message(context, 'Flashlight unavailable.');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _foreground = false;
    _gate.clear();
    unawaited(_updateCamera());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final error = _cameraError;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        _routeVisible = false;
        unawaited(_updateCamera());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('QR Scanner'),
          actions: [
            IconButton(
              tooltip: _torch ? 'Turn flashlight off' : 'Turn flashlight on',
              onPressed: camera == null ? null : _toggleTorch,
              icon: Icon(_torch ? Icons.flash_on : Icons.flash_off_outlined),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(error, textAlign: TextAlign.center),
                              TextButton(
                                onPressed: () {
                                  setState(() => _cameraError = null);
                                  unawaited(_updateCamera());
                                },
                                child: const Text('Retry camera'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : Center(
                        child: camera == null
                            ? Text(
                                _galleryOpen
                                    ? 'Reading image…'
                                    : 'Opening camera…',
                              )
                            : ClipRect(
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    CameraPreview(camera),
                                    IgnorePointer(
                                      child: FractionallySizedBox(
                                        widthFactor: .58,
                                        child: AspectRatio(
                                          aspectRatio: 1,
                                          child: CustomPaint(
                                            painter: _GuideFrame(),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
              ),
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('Align a QR code in the frame.'),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: OutlinedButton.icon(
                  onPressed: _galleryOpen ? null : _fromGallery,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Scan from gallery'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GuideFrame extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const elbow = 22.0;
    final path = Path()
      ..moveTo(0, elbow)
      ..lineTo(0, 0)
      ..lineTo(elbow, 0)
      ..moveTo(size.width - elbow, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, elbow)
      ..moveTo(size.width, size.height - elbow)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width - elbow, size.height)
      ..moveTo(elbow, size.height)
      ..lineTo(0, size.height)
      ..lineTo(0, size.height - elbow);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = Colors.black;
    canvas.drawPath(path, paint);
    paint
      ..strokeWidth = 2
      ..color = Colors.white;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_GuideFrame oldDelegate) => false;
}
