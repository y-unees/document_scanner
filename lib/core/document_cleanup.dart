import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:image/image.dart' as img;

/// Brush positions use the rectified, unrotated page. Size is a fraction of
/// its shorter side so circular strokes stay circular after rotation.
class CleanupStroke {
  const CleanupStroke(this.points, this.radius, {this.erase = false});
  final List<Offset> points;
  final double radius;
  final bool erase;
}

/// An approved local fill. Zero labels leave the underlying pixels alone.
class CleanupEdit {
  CleanupEdit(this.width, this.height, this.labels, this.colors, this.strokes)
    : revision = DateTime.now().microsecondsSinceEpoch;
  final int revision;
  final int width;
  final int height;
  final Uint8List labels;
  final List<int> colors;
  final List<CleanupStroke> strokes;
}

Uint8List rasterizeCleanup(int width, int height, List<CleanupStroke> strokes) {
  final mask = Uint8List(width * height);
  for (final stroke in strokes) {
    final radius = math.max(1.0, stroke.radius * math.min(width, height));
    void dab(Offset point) {
      final x = point.dx * (width - 1), y = point.dy * (height - 1);
      final left = math.max(0, (x - radius).floor());
      final right = math.min(width - 1, (x + radius).ceil());
      final top = math.max(0, (y - radius).floor());
      final bottom = math.min(height - 1, (y + radius).ceil());
      for (var row = top; row <= bottom; row++) {
        for (var col = left; col <= right; col++) {
          final dx = col - x, dy = row - y;
          if (dx * dx + dy * dy <= radius * radius) {
            mask[row * width + col] = stroke.erase ? 0 : 1;
          }
        }
      }
    }

    if (stroke.points.isEmpty) continue;
    dab(stroke.points.first);
    for (var i = 1; i < stroke.points.length; i++) {
      final a = stroke.points[i - 1], b = stroke.points[i];
      final distance = Offset(
        (b.dx - a.dx) * width,
        (b.dy - a.dy) * height,
      ).distance;
      final steps = math.max(1, (distance / math.max(1, radius * .5)).ceil());
      for (var step = 1; step <= steps; step++) {
        dab(Offset.lerp(a, b, step / steps)!);
      }
    }
  }
  return mask;
}

/// Estimates a fill from unselected paper surrounding each region. Rejects
/// mixed borders so a candidate cannot spread ink across a selection.
CleanupEdit? planCleanup(img.Image image, List<CleanupStroke> strokes) {
  final width = image.width, height = image.height;
  final mask = rasterizeCleanup(width, height, strokes);
  final count = mask.fold<int>(0, (total, pixel) => total + pixel);
  if (count == 0) return null;
  if (count > width * height * .065) {
    throw const FormatException('Select a smaller area on a blank margin.');
  }
  final marks = Uint8List(mask.length);
  final seenBorder = Uint8List(mask.length);
  final queue = Int32List(count);
  final colors = <int>[0];
  for (var start = 0; start < mask.length; start++) {
    if (mask[start] == 0 || marks[start] != 0) continue;
    if (colors.length >= 64) {
      throw const FormatException(
        'Select fewer areas before previewing cleanup.',
      );
    }
    final label = colors.length;
    var tail = 1;
    queue[0] = start;
    marks[start] = label;
    final luminance = <int>[], red = <int>[], green = <int>[], blue = <int>[];
    void visit(int x, int y) {
      final j = y * width + x;
      if (mask[j] != 0 && marks[j] == 0) {
        marks[j] = label;
        queue[tail++] = j;
      }
    }

    for (var i = 0; i < tail; i++) {
      final j = queue[i];
      final x = j % width, y = j ~/ width;
      if (x > 0) visit(x - 1, y);
      if (x + 1 < width) visit(x + 1, y);
      if (y > 0) visit(x, y - 1);
      if (y + 1 < height) visit(x, y + 1);
      for (final (dx, dy) in const [
        (4, 0),
        (-4, 0),
        (0, 4),
        (0, -4),
        (4, 4),
        (4, -4),
        (-4, 4),
        (-4, -4),
      ]) {
        final bx = x + dx, by = y + dy;
        if (bx < 0 || bx >= width || by < 0 || by >= height) continue;
        final index = by * width + bx;
        if (mask[index] != 0 || seenBorder[index] == label) continue;
        seenBorder[index] = label;
        final pixel = image.getPixel(bx, by);
        red.add(pixel.r.toInt());
        green.add(pixel.g.toInt());
        blue.add(pixel.b.toInt());
        luminance.add(pixel.luminance.round());
      }
    }
    if (luminance.length < 12) {
      throw const FormatException(
        'There is too little surrounding paper to preview this selection.',
      );
    }
    luminance.sort();
    int quantile(double q) => luminance[((luminance.length - 1) * q).round()];
    final middle = quantile(.5);
    final dark = luminance.where((v) => v < middle - 27).length;
    if (quantile(.9) - quantile(.1) > 23 ||
        dark * 30 > luminance.length ||
        middle < 105 ||
        _containsFineInk(image, marks, queue, tail, label, middle)) {
      throw const FormatException(
        'This area may contain writing or uneven background. Select a blank margin, or retake the photo if information is covered.',
      );
    }
    int median(List<int> channel) {
      channel.sort();
      return channel[channel.length ~/ 2];
    }

    colors.add(median(red) << 16 | median(green) << 8 | median(blue));
  }
  return CleanupEdit(
    width,
    height,
    marks,
    List.unmodifiable(colors),
    List.unmodifiable(strokes),
  );
}

bool _containsFineInk(
  img.Image image,
  Uint8List labels,
  Int32List queue,
  int count,
  int label,
  int background,
) {
  var thin = 0;
  for (var i = 0; i < count; i++) {
    final pos = queue[i], width = image.width;
    final x = pos % width, y = pos ~/ width;
    if (x < 2 || y < 2 || x >= width - 2 || y >= image.height - 2) continue;
    if (image.getPixel(x, y).luminance > background - 65) continue;
    bool light(int a, int b) =>
        labels[b * width + a] == label &&
        image.getPixel(a, b).luminance >= background - 20;
    final horizontal = light(x - 2, y) && light(x + 2, y);
    final vertical = light(x, y - 2) && light(x, y + 2);
    if ((horizontal || vertical) && ++thin >= 5) return true;
  }
  return false;
}

void applyCleanup(img.Image image, CleanupEdit? edit) {
  if (edit == null) return;
  final width = image.width, height = image.height;
  final columns = List.generate(width, (x) => (x * edit.width ~/ width));
  for (var y = 0; y < height; y++) {
    final row = (y * edit.height ~/ height) * edit.width;
    for (var x = 0; x < width; x++) {
      final label = edit.labels[row + columns[x]];
      if (label == 0) continue;
      final color = edit.colors[label];
      image.setPixelRgb(x, y, color >> 16, (color >> 8) & 255, color & 255);
    }
  }
}
