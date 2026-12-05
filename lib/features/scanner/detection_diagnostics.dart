part of 'document_geometry.dart';

enum DetectionConfidence { high, medium, low }

DetectionConfidence confidenceOf(Boundary? boundary) {
  final confidence = boundary?.confidence ?? 0;
  if (confidence >= .88) return DetectionConfidence.high;
  if (confidence >= .55) return DetectionConfidence.medium;
  return DetectionConfidence.low;
}

/// Supplied only by the development harness or an explicitly enabled debug build.
/// Captured rasters contain private document pixels and are never uploaded.
class DetectionTrace {
  DetectionTrace({this.images = false});
  final bool images;
  int originalWidth = 0, originalHeight = 0, exifOrientation = 1;
  int processingWidth = 0, processingHeight = 0;
  int edges = 0, contours = 0, quadrilaterals = 0;
  double elapsedMilliseconds = 0;
  String? exception;
  Boundary? selected;
  final stages = <String, img.Image>{};
  final rejected = <String, int>{};
  final candidates = <Map<String, Object>>[];

  void reject(String reason) =>
      rejected.update(reason, (count) => count + 1, ifAbsent: () => 1);

  void candidate(
    String source,
    double rank,
    double confidence,
    List<Offset> corners,
  ) {
    candidates.add({
      'strategy': source,
      'rank': rank,
      'confidence': confidence,
      'corners': _points(corners),
    });
  }

  List<List<double>> _points(List<Offset> corners) =>
      corners.map((p) => [p.dx, p.dy]).toList();

  void raster(String name, Uint8List values, int width, int height) {
    if (!images) return;
    final image = img.Image(width: width, height: height);
    for (final p in image) {
      final value = values[p.y * width + p.x];
      p.setRgb(value, value, value);
    }
    stages[name] = image;
  }

  void overlay(img.Image input) {
    if (!images) return;
    final image = img.Image.from(input);
    void draw(List<List<num>> points, img.Color color) {
      for (var i = 0; i < 4; i++) {
        final p = points[i], q = points[(i + 1) % 4];
        img.drawLine(
          image,
          x1: (p[0] * (image.width - 1)).round(),
          y1: (p[1] * (image.height - 1)).round(),
          x2: (q[0] * (image.width - 1)).round(),
          y2: (q[1] * (image.height - 1)).round(),
          color: color,
        );
      }
    }

    final ranked = candidates.toList()
      ..sort((a, b) => (b['rank']! as double).compareTo(a['rank']! as double));
    for (final entry in ranked.take(12)) {
      draw(entry['corners']! as List<List<double>>, img.ColorRgb8(255, 180, 0));
    }
    stages['candidates'] = img.Image.from(image);
    final boundary = selected;
    if (boundary != null) {
      draw(_points(boundary.corners), img.ColorRgb8(42, 245, 94));
    }
    stages['selected'] = image;
  }

  Map<String, Object?> toJson() => {
    'original': [originalWidth, originalHeight],
    'processing': [processingWidth, processingHeight],
    'exifOrientation': exifOrientation,
    'milliseconds': elapsedMilliseconds,
    'edgesAcrossPasses': edges,
    'contoursAcrossPasses': contours,
    'quadrilateralsAcrossPasses': quadrilaterals,
    'candidates': candidates,
    'rejections': rejected,
    'confidence': selected?.confidence,
    'corners': selected == null ? null : _points(selected!.corners),
    'status': exception != null ? 'error' : confidenceOf(selected).name,
    'exception': exception,
  };
}
