import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:image/image.dart' as img;

part 'boundary_detection.dart';
part 'line_detection.dart';
part 'detection_diagnostics.dart';

double _cross(Offset a, Offset b, Offset c) =>
    (b.dx - a.dx) * (c.dy - a.dy) - (b.dy - a.dy) * (c.dx - a.dx);

double _area(List<Offset> points) {
  var sum = 0.0;
  for (var i = 0; i < points.length; i++) {
    final a = points[i];
    final b = points[(i + 1) % points.length];
    sum += a.dx * b.dy - a.dy * b.dx;
  }
  return sum / 2;
}

bool validCrop(List<Offset> points) =>
    points.length == 4 &&
    points.every((p) => p.dx >= 0 && p.dx <= 1 && p.dy >= 0 && p.dy <= 1) &&
    _area(points) > .002 &&
    List.generate(
      4,
      (i) => _cross(points[i], points[(i + 1) % 4], points[(i + 2) % 4]),
    ).every((cross) => cross > .0001);

Offset cropHandlePosition(List<Offset> corners, int handle) => handle < 4
    ? corners[handle]
    : (corners[handle - 4] + corners[(handle - 3) % 4]) / 2;

/// Moves one vertex or a complete edge in display-space pixels.
List<Offset> moveCropHandle(
  List<Offset> corners,
  int handle,
  Offset pixels,
  Size display,
) {
  final edge = handle >= 4;
  final a = handle % 4;
  final b = (a + 1) % 4;
  var movement = pixels;
  if (edge) {
    final side = corners[b] - corners[a];
    final tangent = Offset(side.dx * display.width, side.dy * display.height);
    if (tangent.distance == 0) return corners;
    final normal = Offset(-tangent.dy, tangent.dx) / tangent.distance;
    movement = normal * (pixels.dx * normal.dx + pixels.dy * normal.dy);
  }
  final delta = Offset(
    movement.dx / display.width,
    movement.dy / display.height,
  );
  if (delta.distanceSquared < 1e-14) return corners;
  List<Offset> at(double fraction) => List.generate(
    4,
    (index) => index == a || (edge && index == b)
        ? corners[index] + delta * fraction
        : corners[index],
  );

  final proposed = at(1);
  if (validCrop(proposed)) return proposed;
  // Clamp both vertices together so the edge keeps its direction at bounds.
  var low = 0.0, high = 1.0;
  for (var i = 0; i < 14; i++) {
    final middle = (low + high) / 2;
    if (validCrop(at(middle))) {
      low = middle;
    } else {
      high = middle;
    }
  }
  return low == 0 ? corners : at(low);
}

List<Offset> _hull(List<Offset> points) {
  points.sort(
    (a, b) => a.dx == b.dx ? a.dy.compareTo(b.dy) : a.dx.compareTo(b.dx),
  );
  List<Offset> half(Iterable<Offset> ordered) {
    final result = <Offset>[];
    for (final p in ordered) {
      while (result.length > 1 &&
          _cross(result[result.length - 2], result.last, p) <= 0) {
        result.removeLast();
      }
      result.add(p);
    }
    if (result.isNotEmpty) result.removeLast();
    return result;
  }

  return [...half(points), ...half(points.reversed)];
}

img.Image rectify(img.Image source, List<Offset> crop) {
  if (!validCrop(crop)) {
    throw const FormatException('The crop corners must form a convex shape.');
  }
  final [a, b, c, d] = crop
      .map((p) => Offset(p.dx * (source.width - 1), p.dy * (source.height - 1)))
      .toList();
  final width = math.max(
    1,
    math.max((a - b).distance, (d - c).distance).round() + 1,
  );
  final height = math.max(
    1,
    math.max((a - d).distance, (b - c).distance).round() + 1,
  );
  final delta = a - b + c - d;
  final u = b - c;
  final v = d - c;
  final det = u.dx * v.dy - v.dx * u.dy;
  final g = det == 0 ? 0.0 : (delta.dx * v.dy - v.dx * delta.dy) / det;
  final h = det == 0 ? 0.0 : (u.dx * delta.dy - delta.dx * u.dy) / det;
  final bx = b * (1 + g) - a;
  final dy = d * (1 + h) - a;
  final result = img.Image(width: width, height: height, numChannels: 3);
  for (final pixel in result) {
    final x = pixel.x / math.max(1, width - 1);
    final y = pixel.y / math.max(1, height - 1);
    final divisor = g * x + h * y + 1;
    final sx = ((bx.dx * x + dy.dx * y + a.dx) / divisor)
        .clamp(0, source.width - 1)
        .toDouble();
    final sy = ((bx.dy * x + dy.dy * y + a.dy) / divisor)
        .clamp(0, source.height - 1)
        .toDouble();
    pixel.set(
      source.getPixelInterpolate(
        sx,
        sy,
        interpolation: img.Interpolation.linear,
      ),
    );
  }
  return result;
}
