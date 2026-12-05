import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/ui.dart';
import '../../core/design.dart';
import '../document_editor/draft_store.dart';
import 'live_boundary.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({this.singlePage = false, this.capture, super.key});
  final bool singlePage;
  final Future<CaptureJournal?>? capture;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  String? _error;
  bool _busy = false;
  bool _torch = false;
  int _generation = 0;
  Future<void> _release = Future.value();
  final _pages = <String>[];
  final _temporaryPages = <String>[];
  CaptureJournal? _capture;
  final _stability = CaptureStability();
  final _clock = Stopwatch()..start();
  var _lastFrame = -400;
  var _analyzing = false;
  var _streaming = false;
  var _automatic = false;
  var _liveCapable = false;
  var _handedOff = false;
  var _reviewingExit = false;
  final _outline = ValueNotifier<List<Offset>?>(null);
  Future<LiveFrameWorker>? _worker;
  DeviceOrientation? _trackingOrientation;
  int _trackingEpoch = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  Future<void> _open() async {
    final request = ++_generation;
    CameraController? next;
    try {
      await _release;
      final cameras = await availableCameras();
      if (!mounted || request != _generation) return;
      if (cameras.isEmpty) {
        throw const FormatException('No camera is available on this device.');
      }
      final rear = cameras.where(
        (camera) => camera.lensDirection == CameraLensDirection.back,
      );
      next = CameraController(
        rear.firstOrNull ?? cameras.first,
        ResolutionPreset.max,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      _camera = next;
      await next.initialize();
      if (!mounted || request != _generation) return;
      setState(() {
        _error = null;
        _liveCapable =
            Platform.isAndroid &&
            next!.description.lensDirection == CameraLensDirection.back;
      });
      await _startStream(next);
    } catch (error) {
      if (!mounted || request != _generation) return;
      _close();
      setState(
        () => _error =
            error is CameraException &&
                error.code.startsWith('CameraAccessDenied')
            ? 'Allow camera access in Android settings, then try again. You can also import images.'
            : errorText(error),
      );
    }
  }

  void _close() {
    _generation++;
    final camera = _camera;
    _camera = null;
    _torch = false;
    _outline.value = null;
    _trackingOrientation = null;
    _trackingEpoch++;
    final worker = _worker;
    _worker = null;
    if (worker != null) {
      unawaited(worker.then((value) => value.close(), onError: (Object _) {}));
    }
    _stability.resetTracking();
    if (camera != null) {
      _release = camera.dispose().catchError(
        (Object error) => debugPrint('Camera release: $error'),
      );
    }
  }

  Future<void> _startStream(CameraController camera) async {
    if (!_liveCapable ||
        _streaming ||
        camera.value.isStreamingImages ||
        !mounted ||
        !identical(camera, _camera)) {
      return;
    }
    _streaming = true;
    try {
      await camera.startImageStream(
        (frame) => unawaited(_frame(frame, camera)),
      );
    } catch (error) {
      if (mounted && identical(camera, _camera)) {
        setState(() {
          _liveCapable = _automatic = false;
          _outline.value = null;
        });
      }
      debugPrint('Live scan stream: $error');
    } finally {
      _streaming = false;
    }
  }

  Future<void> _frame(CameraImage frame, CameraController camera) async {
    final now = _clock.elapsedMilliseconds;
    if (_busy ||
        _analyzing ||
        now - _lastFrame < 340 ||
        !mounted ||
        !identical(camera, _camera)) {
      return;
    }
    _lastFrame = now;
    final aspect = frame.width / frame.height;
    final previewAspect = camera.value.aspectRatio;
    if ((aspect / previewAspect - 1).abs() > .07 ||
        frame.width * frame.height > 2200000) {
      setState(() {
        _liveCapable = _automatic = false;
        _outline.value = null;
      });
      try {
        await camera.stopImageStream();
      } catch (error) {
        debugPrint('Stop unsupported scan stream: $error');
      }
      return;
    }
    final sampled = sampleFrame(frame);
    if (sampled == null) return;
    final frameSize = Size(frame.width.toDouble(), frame.height.toDouble());
    final previewSize = camera.value.previewSize!;
    _analyzing = true;
    final orientation = camera.value.deviceOrientation;
    if (_trackingOrientation != orientation) {
      _trackingOrientation = orientation;
      _stability.resetTracking();
      _outline.value = null;
    }
    final epoch = _trackingEpoch;
    try {
      final worker = await (_worker ??= LiveFrameWorker.start());
      if (!mounted || epoch != _trackingEpoch) return;
      final boundary = await worker.analyze(sampled);
      if (!mounted ||
          _busy ||
          epoch != _trackingEpoch ||
          _clock.elapsedMilliseconds - now > 600 ||
          !identical(camera, _camera) ||
          orientation != camera.value.deviceOrientation) {
        return;
      }
      final deviceTurns = switch (orientation) {
        DeviceOrientation.portraitUp => 0,
        DeviceOrientation.landscapeLeft => 1,
        DeviceOrientation.portraitDown => 2,
        DeviceOrientation.landscapeRight => 3,
      };
      final turns = camera.description.sensorOrientation ~/ 90 - deviceTurns;
      final mapped = projectLiveBoundary(
        boundary,
        frameSize,
        previewSize,
        turns,
      );
      final wasLatched = _stability.waitingForNextPage;
      final capture = _stability.update(mapped, sampledAtMs: now);
      _outline.value = _stability.corners;
      if (_automatic && wasLatched != _stability.waitingForNextPage) {
        setState(() {});
      }
      if (_automatic && capture) unawaited(_take());
    } catch (error) {
      debugPrint('Live scan frame: $error');
    } finally {
      _analyzing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      // The permission dialog can temporarily make the activity inactive.
      if (_camera?.value.isInitialized ?? false) {
        setState(_close);
      }
    } else if (state == AppLifecycleState.resumed &&
        _camera == null &&
        _error == null) {
      unawaited(_open());
    }
  }

  Future<void> _take() async {
    final camera = _camera;
    if (camera == null || _busy || _streaming || _reviewingExit) return;
    _trackingEpoch++;
    setState(() => _busy = true);
    try {
      if (camera.value.isStreamingImages) await camera.stopImageStream();
      final image = await camera.takePicture();
      final capture = _capture ??= await widget.capture;
      var path = image.path;
      if (capture != null) {
        try {
          path = await capture.add(path);
        } finally {
          await _removeTemporary(image.path);
        }
      }
      if (mounted) {
        if (capture == null) _temporaryPages.add(path);
        unawaited(HapticFeedback.lightImpact());
        _stability.captured();
        setState(() {
          _pages.add(path);
          _outline.value = null;
        });
        if (widget.singlePage) _finish();
      } else if (capture == null) {
        await _removeTemporary(path);
      }
    } catch (error) {
      if (mounted) {
        message(context, 'Could not take the picture. ${errorText(error)}');
      }
    } finally {
      if (mounted && !_handedOff) {
        setState(() => _busy = false);
        await _startStream(camera);
      }
    }
  }

  Future<void> _removeTemporary(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException catch (error) {
      debugPrint('Capture cleanup: ${error.osError?.errorCode}');
    }
  }

  void _finish() {
    _handedOff = true;
    context.pop(List<String>.of(_pages));
  }

  Future<void> _leave() async {
    if (_busy || _reviewingExit) return;
    if (_pages.isEmpty) {
      context.pop();
      return;
    }
    _reviewingExit = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard captured pages?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep scanning'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    try {
      if (mounted && discard == true) {
        await _capture?.discard();
        if (mounted) context.pop();
      }
    } catch (error) {
      if (mounted) {
        message(
          context,
          'Could not discard captured pages. ${errorText(error)}',
        );
      }
    } finally {
      _reviewingExit = false;
    }
  }

  Future<void> _flash() async {
    final camera = _camera;
    if (camera == null) return;
    try {
      final next = !_torch;
      await camera.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted && identical(camera, _camera)) setState(() => _torch = next);
    } catch (_) {
      if (mounted) message(context, 'Flash is unavailable on this camera.');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _close();
    _outline.dispose();
    if (!_handedOff) {
      for (final path in _temporaryPages) {
        unawaited(_removeTemporary(path));
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final ready = camera?.value.isInitialized ?? false;
    return PopScope<List<String>>(
      canPop: !_busy && _pages.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Scan document'),
          leading: IconButton(
            tooltip: 'Back',
            onPressed: _busy ? null : _leave,
            icon: const Icon(Icons.arrow_back),
          ),
          actions: [
            IconButton(
              tooltip: _torch ? 'Turn flashlight off' : 'Turn flashlight on',
              onPressed: ready && !_busy ? _flash : null,
              icon: Icon(_torch ? Icons.flash_on : Icons.flash_off),
            ),
          ],
        ),
        body: _error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Notice(
                      Icons.no_photography_outlined,
                      'Camera unavailable',
                      _error!,
                    ),
                    OutlinedButton(
                      onPressed: () {
                        setState(() => _error = null);
                        unawaited(_open());
                      },
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              )
            : !ready
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Expanded(
                    child: ColoredBox(
                      color: Colors.black,
                      child: Center(
                        child: CameraPreview(
                          camera!,
                          child: CustomPaint(painter: _LiveOutline(_outline)),
                        ),
                      ),
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_liveCapable)
                            SizedBox(
                              width: 240,
                              child: OptionBar<bool>(
                                values: const [false, true],
                                selected: _automatic,
                                label: (automatic) =>
                                    automatic ? 'Auto' : 'Manual',
                                onChanged: _busy
                                    ? null
                                    : (automatic) => setState(() {
                                        _automatic = automatic;
                                        _trackingEpoch++;
                                        _stability.resetTracking();
                                      }),
                              ),
                            ),
                          if (_automatic)
                            Text(
                              _stability.waitingForNextPage
                                  ? 'Move away, then frame the next page'
                                  : 'Hold the document steady',
                            ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    if (_pages.isNotEmpty)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
                                        child: Image.file(
                                          File(_pages.last),
                                          width: 37,
                                          height: 46,
                                          fit: BoxFit.cover,
                                          cacheWidth: 90,
                                          excludeFromSemantics: true,
                                        ),
                                      ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        '${_pages.length} ${_pages.length == 1 ? 'page' : 'pages'}',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Semantics(
                                button: true,
                                label: 'Capture page',
                                child: FilledButton(
                                  style: FilledButton.styleFrom(
                                    shape: const CircleBorder(),
                                    padding: EdgeInsets.zero,
                                    fixedSize: const Size.square(68),
                                  ),
                                  onPressed: _busy ? null : _take,
                                  child: _busy
                                      ? const SizedBox.square(
                                          dimension: 22,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.camera_alt_outlined,
                                          size: 28,
                                        ),
                                ),
                              ),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    onPressed: _busy || _pages.isEmpty
                                        ? null
                                        : _finish,
                                    child: const Text('Done'),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _LiveOutline extends CustomPainter {
  _LiveOutline(this.points) : super(repaint: points);
  final ValueNotifier<List<Offset>?> points;

  @override
  void paint(Canvas canvas, Size size) {
    final corners = points.value;
    if (corners == null) return;
    final line = Path()
      ..addPolygon(
        corners
            .map((p) => Offset(p.dx * size.width, p.dy * size.height))
            .toList(),
        true,
      );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = Colors.black,
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_LiveOutline oldDelegate) => points != oldDelegate.points;
}
