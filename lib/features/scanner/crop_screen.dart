import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/image_processing.dart';
import '../../core/models.dart';
import '../../core/ui.dart';
import 'document_geometry.dart';
import 'live_boundary.dart' show rotateUnit;

class CropScreen extends StatefulWidget {
  const CropScreen({required this.page, this.review = false, super.key});
  final ScanPage page;
  final bool review;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  late DetectionConfidence? _confidence =
      widget.review || widget.page.suggestion != null
      ? confidenceOf(widget.page.suggestion)
      : null;
  late List<Offset> _corners = List.of(
    confidenceOf(widget.page.suggestion) == DetectionConfidence.low
        ? widget.page.crop
        : widget.page.suggestion!.corners,
  );
  late final Future<Size> _size = _imageSize();
  int? _drag;
  int? _touchedHandle;
  bool _detecting = false;
  var _revision = 0;
  late int _turns = widget.page.turns;
  Future<Uint8List>? _corrected;

  ScanPage get _result => widget.page.edit(crop: _corners, turns: _turns);

  Future<void> _apply() async {
    final result = _result;
    if (widget.page.cleanup != null && result.cleanup == null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Clear Smart Eraser edits?'),
          content: const Text(
            'Changing the crop clears this page’s Smart Eraser edits.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Apply crop'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    if (mounted) context.pop(result);
  }

  Future<Size> _imageSize() async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(widget.page.thumbnail);
    try {
      final description = await ui.ImageDescriptor.encoded(buffer);
      try {
        return Size(
          description.width.toDouble(),
          description.height.toDouble(),
        );
      } finally {
        description.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  Future<void> _detect() async {
    setState(() => _detecting = true);
    final revision = _revision;
    try {
      final result = await detectCrop(widget.page.source);
      if (!mounted || revision != _revision) return;
      setState(() {
        _confidence = confidenceOf(result);
        if (_confidence != DetectionConfidence.low) _corners = result!.corners;
        _corrected = null;
      });
    } catch (error) {
      if (mounted && revision == _revision) {
        message(context, 'Detection could not run. ${errorText(error)}');
      }
    } finally {
      if (mounted) setState(() => _detecting = false);
    }
  }

  void _move(int index, Offset pixels, Size size) {
    final displayed = _corners
        .map((point) => rotateUnit(point, _turns))
        .toList();
    final next = moveCropHandle(displayed, index, pixels, size);
    if (!identical(displayed, next)) {
      setState(() {
        _revision++;
        _confidence = null;
        _corners = next.map((point) => rotateUnit(point, -_turns)).toList();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Adjust crop'),
        leading: IconButton(
          tooltip: 'Cancel crop',
          onPressed: () => context.pop(),
          icon: const Icon(Icons.close),
        ),
        actions: [
          IconButton(
            tooltip: _corrected == null
                ? 'Preview perspective correction'
                : 'Return to corners',
            onPressed: _detecting
                ? null
                : () => setState(() {
                    _corrected = _corrected == null
                        ? documentPreview(_result)
                        : null;
                  }),
            icon: Icon(
              _corrected == null ? Icons.preview_outlined : Icons.crop,
            ),
          ),
          IconButton(
            tooltip: 'Rotate right',
            onPressed: _detecting
                ? null
                : () => setState(() {
                    _turns = (_turns + 1) % 4;
                    if (_corrected != null) {
                      _corrected = documentPreview(_result);
                    }
                  }),
            icon: const Icon(Icons.rotate_right),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
              child: Text(
                _corrected != null
                    ? 'Perspective preview'
                    : switch (_confidence) {
                        DetectionConfidence.high =>
                          'Boundary found. Review the corners.',
                        DetectionConfidence.medium =>
                          'Suggested boundary. Check each corner.',
                        DetectionConfidence.low =>
                          'No clear boundary. Adjust the corners or retry.',
                        null => 'Drag a corner or edge to refine the scan.',
                      },
                textAlign: TextAlign.center,
              ),
            ),
            Expanded(
              child: _corrected != null
                  ? FutureBuilder<Uint8List>(
                      future: _corrected,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Center(
                            child: Text(errorText(snapshot.error!)),
                          );
                        }
                        return snapshot.connectionState != ConnectionState.done
                            ? const Center(child: CircularProgressIndicator())
                            : InteractiveViewer(
                                child: Center(
                                  child: Image.memory(
                                    snapshot.data!,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              );
                      },
                    )
                  : FutureBuilder<Size>(
                      future: _size,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Center(
                            child: Text(errorText(snapshot.error!)),
                          );
                        }
                        final size = snapshot.data;
                        if (size == null) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        return LayoutBuilder(
                          builder: (context, constraints) {
                            final area = Offset.zero & constraints.biggest;
                            if (area.width <= 48 || area.height <= 48) {
                              return const SizedBox.shrink();
                            }
                            final bounds = area.deflate(24);
                            final imageSize = applyBoxFit(
                              BoxFit.contain,
                              _turns.isEven
                                  ? size
                                  : Size(size.height, size.width),
                              bounds.size,
                            ).destination;
                            final frame = Alignment.center.inscribe(
                              imageSize,
                              bounds,
                            );
                            Offset project(Offset p) => Offset(
                              frame.left + p.dx * frame.width,
                              frame.top + p.dy * frame.height,
                            );
                            final displayed = _corners
                                .map((point) => rotateUnit(point, _turns))
                                .toList();
                            final targets = List.generate(
                              8,
                              (i) => project(cropHandlePosition(displayed, i)),
                            );
                            Widget photo() => RotatedBox(
                              quarterTurns: _turns,
                              child: Image.file(
                                File(widget.page.thumbnail),
                                fit: BoxFit.fill,
                              ),
                            );
                            final drag = _drag;
                            return Stack(
                              children: [
                                Positioned.fromRect(
                                  rect: frame,
                                  child: photo(),
                                ),
                                Positioned.fill(
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: _CropOverlay(frame, displayed),
                                    ),
                                  ),
                                ),
                                Positioned.fill(
                                  child: GestureDetector(
                                    excludeFromSemantics: true,
                                    behavior: HitTestBehavior.opaque,
                                    onPanDown: (details) {
                                      _touchedHandle = null;
                                      var nearest = 24.0 * 24.0;
                                      for (var i = 0; i < targets.length; i++) {
                                        final distance =
                                            (targets[i] - details.localPosition)
                                                .distanceSquared;
                                        if (distance < nearest) {
                                          nearest = distance;
                                          _touchedHandle = i;
                                        }
                                      }
                                    },
                                    onPanStart: (_) =>
                                        setState(() => _drag = _touchedHandle),
                                    onPanUpdate: (details) {
                                      final handle = _drag;
                                      if (handle != null) {
                                        _move(
                                          handle,
                                          details.delta,
                                          frame.size,
                                        );
                                      }
                                    },
                                    onPanEnd: (_) =>
                                        setState(() => _drag = null),
                                    onPanCancel: () =>
                                        setState(() => _drag = null),
                                  ),
                                ),
                                for (var i = 0; i < 8; i++)
                                  Positioned.fromRect(
                                    rect: Rect.fromCenter(
                                      center: targets[i],
                                      width: 48,
                                      height: 48,
                                    ),
                                    child: IgnorePointer(
                                      child: Semantics(
                                        container: true,
                                        label:
                                            const [
                                              'Top left corner',
                                              'Top right corner',
                                              'Bottom right corner',
                                              'Bottom left corner',
                                              'Top edge midpoint',
                                              'Right edge midpoint',
                                              'Bottom edge midpoint',
                                              'Left edge midpoint',
                                            ][i < 4
                                                ? (i + _turns) % 4
                                                : 4 + (i - 4 + _turns) % 4],
                                        child: const SizedBox.expand(),
                                      ),
                                    ),
                                  ),
                                if (drag != null)
                                  Positioned(
                                    top: 10,
                                    left:
                                        cropHandlePosition(displayed, drag).dx >
                                            .5
                                        ? 10
                                        : null,
                                    right:
                                        cropHandlePosition(
                                              displayed,
                                              drag,
                                            ).dx <=
                                            .5
                                        ? 10
                                        : null,
                                    child: IgnorePointer(
                                      child: _Magnifier(
                                        focus: cropHandlePosition(
                                          displayed,
                                          drag,
                                        ),
                                        size: imageSize,
                                        child: photo(),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _detecting ? null : _detect,
                    child: Text(_detecting ? 'Detecting…' : 'Auto detect'),
                  ),
                  TextButton(
                    onPressed: _detecting
                        ? null
                        : () => setState(() {
                            _corners = List.of(fullCrop);
                            _confidence = null;
                            _corrected = null;
                          }),
                    child: const Text('Reset'),
                  ),
                  FilledButton(
                    onPressed: _detecting ? null : _apply,
                    child: const Text('Apply crop'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Magnifier extends StatelessWidget {
  const _Magnifier({
    required this.focus,
    required this.size,
    required this.child,
  });
  final Offset focus;
  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const diameter = 108.0;
    const zoom = 2.6;
    return SizedBox.square(
      dimension: diameter,
      child: ClipOval(
        child: Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: Colors.black)),
            Positioned(
              left: diameter / 2 - size.width * zoom * focus.dx,
              top: diameter / 2 - size.height * zoom * focus.dy,
              width: size.width * zoom,
              height: size.height * zoom,
              child: child,
            ),
            Center(
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 2),
                  shape: BoxShape.circle,
                  color: Colors.black38,
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 3),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropOverlay extends CustomPainter {
  const _CropOverlay(this.frame, this.corners);
  final Rect frame;
  final List<Offset> corners;

  @override
  void paint(Canvas canvas, Size size) {
    final points = corners
        .map(
          (p) => Offset(
            frame.left + p.dx * frame.width,
            frame.top + p.dy * frame.height,
          ),
        )
        .toList();
    final quad = Path()..addPolygon(points, true);
    canvas.drawPath(
      quad,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = Colors.black,
    );
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(frame), quad),
      Paint()..color = Colors.black54,
    );
    canvas.drawPath(
      quad,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    for (final point in points) {
      canvas.drawCircle(point, 11, Paint()..color = Colors.black87);
      canvas.drawCircle(point, 8, Paint()..color = Colors.white);
    }
    for (var i = 0; i < 4; i++) {
      final midpoint = (points[i] + points[(i + 1) % 4]) / 2;
      canvas.drawCircle(midpoint, 8, Paint()..color = Colors.black87);
      canvas.drawCircle(midpoint, 5, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_CropOverlay oldDelegate) =>
      frame != oldDelegate.frame || corners != oldDelegate.corners;
}
