import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;

import '../../core/document_cleanup.dart';
import '../../core/image_processing.dart';
import '../../core/models.dart';
import '../../core/ui.dart';
import '../scanner/live_boundary.dart' show rotateUnit;

enum _Tool { draw, erase, navigate }

class SmartEraserScreen extends StatefulWidget {
  const SmartEraserScreen({required this.page, super.key});

  final ScanPage page;

  @override
  State<SmartEraserScreen> createState() => _SmartEraserScreenState();
}

class _SmartEraserScreenState extends State<SmartEraserScreen> {
  final _transform = TransformationController();
  final _undo = <List<CleanupStroke>>[];
  final _redo = <List<CleanupStroke>>[];
  late final _base = _loadBase();
  late var _strokes = widget.page.cleanup?.strokes ?? const <CleanupStroke>[];
  List<Offset>? _active;
  var _tool = _Tool.draw;
  var _radius = .018;
  var _working = false;
  var _validated = false;
  var _comparing = false;
  var _after = true;
  Uint8List? _preview;
  CleanupEdit? _plan;

  ScanPage get _original =>
      widget.page.withCleanup(null).edit(filter: DocFilter.original);

  Future<({Uint8List bytes, Size size})> _loadBase() async {
    final bytes = await documentPreview(_original);
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        return (
          bytes: bytes,
          size: Size(descriptor.width.toDouble(), descriptor.height.toDouble()),
        );
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  void _invalidate() {
    _validated = false;
    _comparing = false;
    _preview = null;
    _plan = null;
  }

  void _change(List<CleanupStroke> next) {
    if (_undo.length == 40) _undo.removeAt(0);
    _undo.add(_strokes);
    _redo.clear();
    _strokes = next;
    _invalidate();
  }

  void _restore(List<List<CleanupStroke>> from, List<List<CleanupStroke>> to) {
    setState(() {
      to.add(_strokes);
      _strokes = from.removeLast();
      _invalidate();
    });
  }

  void _pickTool(_Tool tool) => setState(() {
    _tool = tool;
    _comparing = false;
    _active = null;
  });

  void _track(Offset point, Rect rect, {required bool start}) {
    if (!rect.contains(point)) return;
    final normalized = rotateUnit(
      Offset(
        (point.dx - rect.left) / rect.width,
        (point.dy - rect.top) / rect.height,
      ),
      -widget.page.turns,
    );
    if (start) {
      if (_strokes.length >= 160) {
        message(context, 'Reset the selection or undo a stroke to continue.');
        return;
      }
      setState(() => _active = [normalized]);
    } else {
      final active = _active;
      if (active == null ||
          active.length >= 1200 ||
          (active.last - normalized).distance < .001) {
        return;
      }
      setState(() => active.add(normalized));
    }
  }

  void _commitStroke() {
    final current = _active;
    if (current == null) return;
    setState(() {
      _active = null;
      _change([
        ..._strokes,
        CleanupStroke(current, _radius, erase: _tool == _Tool.erase),
      ]);
    });
  }

  Future<void> _previewSelection() async {
    setState(() => _working = true);
    try {
      final plan = await previewCleanup(_original, _strokes);
      if (!mounted) return;
      final bytes = plan == null
          ? (await _base).bytes
          : await documentPreview(_original.withCleanup(plan));
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _preview = bytes;
        _validated = plan != null || widget.page.cleanup != null;
        _comparing = plan != null || widget.page.cleanup != null;
        _after = true;
        _tool = _Tool.navigate;
      });
      if (plan == null && widget.page.cleanup == null) {
        message(context, 'Brush over an area before previewing cleanup.');
      }
    } catch (error) {
      if (mounted) message(context, errorText(error));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Smart Eraser'),
        leading: IconButton(
          tooltip: 'Cancel Smart Eraser',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
        actions: [
          IconButton(
            tooltip: 'Undo stroke',
            onPressed: _working || _undo.isEmpty
                ? null
                : () => _restore(_undo, _redo),
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Redo stroke',
            onPressed: _working || _redo.isEmpty
                ? null
                : () => _restore(_redo, _undo),
            icon: const Icon(Icons.redo),
          ),
          IconButton(
            tooltip: 'Reset selection',
            onPressed: _working || _strokes.isEmpty
                ? null
                : () => setState(() => _change([])),
            icon: const Icon(Icons.restart_alt),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed:
                  _working || (_strokes.isEmpty && widget.page.cleanup == null)
                  ? null
                  : _previewSelection,
              child: Text(_working ? 'Preparing preview…' : 'Preview cleanup'),
            ),
            FilledButton(
              onPressed: !_validated || _working || _active != null
                  ? null
                  : () =>
                        Navigator.pop(context, widget.page.withCleanup(_plan)),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ContentWidth(
          child: LayoutBuilder(
            builder: (context, constraints) => ListView(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Use on blank paper. If an object covers writing, a stamp, or a signature, retake the photo.',
                  ),
                ),
                SizedBox(
                  height: (constraints.maxHeight - 170).clamp(170.0, 780.0),
                  child: FutureBuilder(
                    future: _base,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Center(child: Text(errorText(snapshot.error!)));
                      }
                      final base = snapshot.data;
                      if (base == null) {
                        return const Center(
                          child: CircularProgressIndicator(
                            semanticsLabel: 'Preparing page',
                          ),
                        );
                      }
                      return _canvas(base.bytes, base.size);
                    },
                  ),
                ),
                const SizedBox(height: 4),
                Center(
                  child: Wrap(
                    spacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final (tool, label, icon) in const [
                        (_Tool.draw, 'Brush', Icons.brush_outlined),
                        (
                          _Tool.erase,
                          'Erase mask',
                          Icons.auto_fix_off_outlined,
                        ),
                        (_Tool.navigate, 'Pan & zoom', Icons.pan_tool_outlined),
                      ])
                        ChoiceChip(
                          avatar: Icon(icon, size: 17),
                          label: Text(label),
                          selected: !_comparing && _tool == tool,
                          onSelected: _working ? null : (_) => _pickTool(tool),
                        ),
                    ],
                  ),
                ),
                if (_comparing)
                  Center(
                    child: SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Before')),
                        ButtonSegment(value: true, label: Text('After')),
                      ],
                      selected: {_after},
                      onSelectionChanged: (value) =>
                          setState(() => _after = value.single),
                    ),
                  )
                else
                  Row(
                    children: [
                      const Text('Brush size'),
                      Expanded(
                        child: Slider(
                          value: _radius,
                          min: .006,
                          max: .06,
                          label: '${(_radius * 200).round()}%',
                          semanticFormatterCallback: (value) =>
                              '${(value * 200).round()} percent',
                          onChanged: _working || _tool == _Tool.navigate
                              ? null
                              : (value) => setState(() => _radius = value),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _canvas(Uint8List before, Size size) {
    final navigate = _tool == _Tool.navigate || _comparing;
    final after = _comparing && _after ? _preview : null;
    final strokes = [
      ..._strokes,
      if (_active != null)
        CleanupStroke(_active!, _radius, erase: _tool == _Tool.erase),
    ];
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewport = constraints.biggest;
          final rect = Alignment.center.inscribe(
            applyBoxFit(BoxFit.contain, size, viewport).destination,
            Offset.zero & viewport,
          );
          return InteractiveViewer(
            transformationController: _transform,
            minScale: 1,
            maxScale: 5,
            panEnabled: navigate,
            scaleEnabled: navigate,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: navigate || _working
                  ? null
                  : (event) {
                      _track(event.localPosition, rect, start: true);
                      _commitStroke();
                    },
              onPanStart: navigate || _working
                  ? null
                  : (event) => _track(event.localPosition, rect, start: true),
              onPanUpdate: navigate || _working
                  ? null
                  : (event) => _track(event.localPosition, rect, start: false),
              onPanEnd: navigate || _working ? null : (_) => _commitStroke(),
              onPanCancel: navigate || _working
                  ? null
                  : () => setState(() => _active = null),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(
                    after ?? before,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    semanticLabel: after == null
                        ? 'Original page'
                        : 'Proposed cleanup',
                  ),
                  if (!_comparing)
                    CustomPaint(
                      painter: _MaskPainter(rect, widget.page.turns, strokes),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MaskPainter extends CustomPainter {
  _MaskPainter(this.rect, this.turns, this.strokes);

  final Rect rect;
  final int turns;
  final List<CleanupStroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    if (strokes.isEmpty) return;
    canvas.save();
    canvas.clipRect(rect);
    canvas.saveLayer(rect, Paint()..color = const Color(0x81000000));
    for (final stroke in strokes) {
      final radius = stroke.radius * rect.shortestSide;
      final paint = Paint()
        ..color = const Color(0xff575757)
        ..blendMode = stroke.erase ? BlendMode.clear : BlendMode.srcOver;
      Offset translate(Offset point) {
        final rotated = rotateUnit(point, turns);
        return Offset(
          rect.left + rotated.dx * rect.width,
          rect.top + rotated.dy * rect.height,
        );
      }

      if (stroke.points.length == 1) {
        canvas.drawCircle(translate(stroke.points.first), radius, paint);
      } else {
        final path = Path()
          ..addPolygon(stroke.points.map(translate).toList(), false);
        canvas.drawPath(
          path,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = radius * 2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MaskPainter oldDelegate) => true;
}
