part of 'document_geometry.dart';

typedef _Line = ({double nx, double ny, double distance, int votes});
typedef _ScoredBoundary = ({Boundary boundary, double rank, double weakest});

const _lineAngles = 90;
final _lineCosines = List.generate(
  _lineAngles,
  (i) => math.cos(i * math.pi / _lineAngles),
);
final _lineSines = List.generate(
  _lineAngles,
  (i) => math.sin(i * math.pi / _lineAngles),
);

// Direction-constrained Hough voting avoids merging a page edge with
// adjacent writing, shadows or table texture in the same connected component.
_ScoredBoundary? _lineBoundary(
  Uint8List luma,
  int w,
  int h,
  DetectionTrace? trace, {
  double minimumConfidence = .84,
}) {
  const angles = _lineAngles;
  final cosines = _lineCosines, sines = _lineSines;
  final center = Offset((w - 1) / 2, (h - 1) / 2);
  final diagonal = center.distance.ceil() + 3;
  final bins = diagonal * 2 + 1;
  final votes = Int32List(angles * bins);
  final edgeImage = trace?.images == true ? Uint8List(luma.length) : null;
  var edgeCount = 0;
  for (var y = 3; y < h - 3; y++) {
    for (var x = 3; x < w - 3; x++) {
      final i = y * w + x;
      final gx = luma[i + 1] - luma[i - 1];
      final gy = luma[i + w] - luma[i - w];
      final strength = gx.abs() + gy.abs();
      if (strength < 6) continue;
      final direction = gx.abs() > gy.abs() ? 1 : w;
      int gradientAt(int j) =>
          (luma[j + direction] - luma[j - direction]).abs();
      final dominant = math.max(gx.abs(), gy.abs());
      if (dominant < gradientAt(i - direction) ||
          dominant <= gradientAt(i + direction)) {
        continue;
      }
      edgeCount++;
      if (edgeImage != null) edgeImage[i] = 255;
      final normal = (math.atan2(gy, gx) * angles / math.pi).round();
      final weight = strength.clamp(6, 21);
      for (var shift = -5; shift <= 5; shift++) {
        final a = (normal + shift) % angles;
        final distance =
            ((x - center.dx) * cosines[a] + (y - center.dy) * sines[a]).round();
        votes[a * bins + diagonal + distance] += weight;
      }
    }
  }
  trace?.edges += edgeCount;
  if (edgeImage != null) trace!.raster('line_edges', edgeImage, w, h);
  final peaks = <({int angle, int distance, int votes})>[];
  final minimumVotes = math.min(w, h) * .48;
  for (var a = 0; a < angles; a++) {
    for (var d = 2; d < bins - 2; d++) {
      final value = votes[a * bins + d];
      if (value < minimumVotes ||
          value <= votes[a * bins + d - 1] ||
          value < votes[a * bins + d + 1]) {
        continue;
      }
      peaks.add((angle: a, distance: d - diagonal, votes: value));
    }
  }
  peaks.sort((a, b) => b.votes.compareTo(a.votes));
  final lines = <_Line>[];
  for (final peak in peaks) {
    final nx = cosines[peak.angle], ny = sines[peak.angle];
    final distance = peak.distance.toDouble();
    if (lines.any((line) {
      final dot = nx * line.nx + ny * line.ny;
      return dot.abs() > .993 &&
          (distance - (dot >= 0 ? line.distance : -line.distance)).abs() < 9;
    })) {
      continue;
    }
    lines.add((nx: nx, ny: ny, distance: distance, votes: peak.votes));
    if (lines.length == 30) break;
  }
  final pairs = <(int, int)>[];
  for (var a = 0; a < lines.length; a++) {
    for (var b = a + 1; b < lines.length; b++) {
      final p = lines[a], q = lines[b];
      final dot = p.nx * q.nx + p.ny * q.ny;
      if (dot.abs() > .79 &&
          (p.distance - (dot >= 0 ? q.distance : -q.distance)).abs() > 15) {
        pairs.add((a, b));
      }
    }
  }
  Offset? intersect(_Line a, _Line b) {
    final det = a.nx * b.ny - a.ny * b.nx;
    if (det.abs() < .44) return null;
    final point =
        center +
        Offset(
          (a.distance * b.ny - b.distance * a.ny) / det,
          (a.nx * b.distance - b.nx * a.distance) / det,
        );
    if (point.dx < 2 || point.dy < 2 || point.dx > w - 3 || point.dy > h - 3) {
      return null;
    }
    return point;
  }

  final intersections = [
    for (var i = 0; i < lines.length; i++)
      [for (var j = 0; j < lines.length; j++) intersect(lines[i], lines[j])],
  ];

  double evidence(Offset a, Offset b) {
    final delta = b - a, length = delta.distance;
    if (length < 16) return 0;
    final normal = Offset(-delta.dy, delta.dx) / length;
    final count = (length / 5).round().clamp(12, 32);
    int sample(Offset p) =>
        luma[p.dy.round().clamp(0, h - 1) * w + p.dx.round().clamp(0, w - 1)];
    var pos = 0, neg = 0, near = 0;
    var contrast = 0.0;
    for (var i = 0; i < count; i++) {
      final point = a + delta * (.035 + (i + .5) * .93 / count);
      var strongest = 0, displacement = 0;
      for (var shift = -4; shift <= 4; shift += 2) {
        final p = point + normal * shift.toDouble();
        final diff = sample(p + normal * 2) - sample(p - normal * 2);
        if (diff.abs() >= strongest.abs()) {
          strongest = diff;
          displacement = shift;
        }
      }
      if (strongest >= 6) pos++;
      if (strongest <= -6) neg++;
      if (strongest.abs() >= 6 && displacement.abs() <= 2) near++;
      contrast += math.min(1, strongest.abs() / 25);
    }
    // Coherence favors a page boundary over a line through alternating texture.
    final score =
        (.53 * math.max(pos, neg) +
            .17 * (pos + neg) +
            .15 * near +
            .15 * contrast) /
        count;
    return pos >= neg ? score : -score;
  }

  // Memoizing a side keyed by its line and two intersections avoids rereading
  // the same image samples for many combinations.
  final sides = <(int, int, int), double>{};
  _ScoredBoundary? best;
  for (var j = 0; j < pairs.length; j++) {
    final (a, b) = pairs[j];
    for (var i = j + 1; i < pairs.length; i++) {
      final (c, d) = pairs[i];
      final p = intersections[a][c], q = intersections[a][d];
      final r = intersections[b][d], s = intersections[b][c];
      if (p == null || q == null || r == null || s == null) continue;
      var corners = [p, q, r, s];
      var area = _area(corners);
      if (area < 0) {
        corners = [p, s, r, q];
        area = -area;
      }
      final coverage = area / (w * h);
      if (coverage < .055 || coverage > .94) {
        trace?.reject('line area');
        continue;
      }
      if (trace != null) trace.quadrilaterals++;
      final normalized = corners
          .map((p) => Offset(p.dx / (w - 1), p.dy / (h - 1)))
          .toList();
      if (!validCrop(normalized)) {
        trace?.reject('line geometry');
        continue;
      }
      final directed = [
        sides.putIfAbsent((a, c, d), () => evidence(p, q)),
        sides.putIfAbsent((d, a, b), () => evidence(q, r)),
        -sides.putIfAbsent((b, c, d), () => evidence(s, r)),
        -sides.putIfAbsent((c, a, b), () => evidence(p, s)),
      ];
      final positives = directed.where((support) => support > 0).length;
      if (positives == 2) {
        trace?.reject('opposed side contrast');
        continue;
      }
      final supports = directed.map((score) => score.abs()).toList()..sort();
      final weakest = supports.first;
      final mean = supports.reduce((a, b) => a + b) / 4;
      if (weakest < .27 || supports[1] < .46 || mean < .58) {
        trace?.reject('line edge support');
        continue;
      }
      final confidence = .68 * mean + .32 * weakest;
      final rank = confidence * .79 + math.sqrt(coverage) * .21;
      trace?.candidate('lines', rank, confidence, normalized);
      if (confidence < minimumConfidence || weakest < .50) {
        trace?.reject('insufficient directional coverage');
        continue;
      }
      if (best != null && rank <= best.rank) continue;
      var first = 0;
      for (var k = 1; k < 4; k++) {
        if (normalized[k].dx + normalized[k].dy <
            normalized[first].dx + normalized[first].dy) {
          first = k;
        }
      }
      best = (
        boundary: (
          corners: List.generate(4, (k) => normalized[(k + first) % 4]),
          confidence: confidence,
        ),
        rank: rank,
        weakest: weakest,
      );
    }
  }
  return best;
}
