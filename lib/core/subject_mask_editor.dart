import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'image_processing.dart';

class SubjectMaskEditor {
  SubjectMaskEditor(Uint8List prediction)
    : _prediction = Uint8List.fromList(prediction),
      mask = Uint8List.fromList(prediction);

  final Uint8List _prediction;
  final _undo = <Uint8List>[];
  final _redo = <Uint8List>[];
  Uint8List mask;
  Uint8List? _stroke;
  Offset? _previous;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void dab(
    Offset local,
    Size canvas, {
    required double radius,
    required bool restore,
  }) {
    if (canvas.isEmpty) return;
    final position = Offset(local.dx / canvas.width, local.dy / canvas.height);
    final shortest = canvas.shortestSide;
    final radii = Offset(
      radius * shortest / canvas.width,
      radius * shortest / canvas.height,
    );
    final before = _previous ?? position;
    final distance = Offset(
      (position.dx - before.dx) / radii.dx,
      (position.dy - before.dy) / radii.dy,
    ).distance;
    final steps = (2 * distance).ceil().clamp(1, 512);
    final stroke = _stroke ??= Uint8List.fromList(mask);
    for (var step = 1; step <= steps; step++) {
      final center = Offset.lerp(before, position, step / steps)!;
      _paint(stroke, center, radii, restore ? 255 : 0);
    }
    _previous = position;
  }

  static void _paint(
    Uint8List target,
    Offset center,
    Offset radii,
    int opacity,
  ) {
    const size = subjectModelEdge;
    final minX = ((center.dx - radii.dx) * size).floor().clamp(0, size);
    final maxX = ((center.dx + radii.dx) * size).ceil().clamp(0, size);
    final minY = ((center.dy - radii.dy) * size).floor().clamp(0, size);
    final maxY = ((center.dy + radii.dy) * size).ceil().clamp(0, size);
    for (var y = minY; y < maxY; y++) {
      final dy = ((y + .5) / size - center.dy) / radii.dy;
      for (var x = minX; x < maxX; x++) {
        final dx = ((x + .5) / size - center.dx) / radii.dx;
        final falloff = ((1 - math.sqrt(dx * dx + dy * dy)) * 4).clamp(0, 1);
        final index = y * size + x;
        target[index] = (target[index] + (opacity - target[index]) * falloff)
            .round();
      }
    }
  }

  void finishStroke({bool cancel = false}) {
    final stroke = _stroke;
    _stroke = null;
    _previous = null;
    if (stroke != null && !cancel) _replace(stroke);
  }

  void reset() => _replace(Uint8List.fromList(_prediction));

  void _replace(Uint8List next) {
    _undo.add(mask);
    if (_undo.length > 24) _undo.removeAt(0);
    _redo.clear();
    mask = next;
  }

  void undo() {
    if (!canUndo) return;
    _redo.add(mask);
    mask = _undo.removeLast();
  }

  void redo() {
    if (!canRedo) return;
    _undo.add(mask);
    mask = _redo.removeLast();
  }
}
