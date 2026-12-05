part of 'document_geometry.dart';

const detectionEdge = 320;
typedef Boundary = ({List<Offset> corners, double confidence});

List<Offset>? detectBoundary(img.Image source) =>
    detectDocument(source)?.corners;

Boundary? detectLiveBoundary(Uint8List luma, int width, int height) {
  if (width < 24 || height < 24 || luma.length != width * height) return null;
  final component = detectLuminance(luma, width, height);
  if ((component?.confidence ?? 0) >= .88) return component;
  final lines = _lineBoundary(
    luma,
    width,
    height,
    null,
    minimumConfidence: .70,
  )?.boundary;
  if (lines == null || lines.confidence <= (component?.confidence ?? 0)) {
    return component;
  }
  // Keep line-only detections as viewfinder suggestions until a strongly
  // supported component is seen. The original still is checked independently.
  return (corners: lines.corners, confidence: math.min(.87, lines.confidence));
}

Boundary? detectDocument(img.Image source, {DetectionTrace? trace}) {
  final scale = math.min(
    1.0,
    detectionEdge / math.max(source.width, source.height),
  );
  final small = scale == 1
      ? source
      : img.copyResize(
          source,
          width: math.max(1, (source.width * scale).round()),
          height: math.max(1, (source.height * scale).round()),
          interpolation: img.Interpolation.average,
        );
  final size = small.width * small.height;
  if (trace != null) {
    trace.processingWidth = small.width;
    trace.processingHeight = small.height;
  }
  final luma = Uint8List(size);
  for (final pixel in small) {
    final index = pixel.y * small.width + pixel.x;
    luma[index] = (pixel.luminanceNormalized * 255).round().clamp(0, 255);
  }
  final w = small.width, h = small.height;
  if (w < 24 || h < 24) return null;
  trace?.raster('grayscale', luma, w, h);
  final component = _capFragment(
    detectLuminance(luma, w, h, trace: trace),
    trace,
  );
  final obvious =
      component != null &&
      component.confidence >= .98 &&
      _area(component.corners) >= .22;
  final lines = obvious
      ? null
      : _capFragment(_lineBoundary(luma, w, h, trace)?.boundary, trace);
  Boundary? result = component;
  if (lines != null &&
      (result == null || lines.confidence > result.confidence - .035)) {
    result = lines;
  }
  if ((result?.confidence ?? 0) < .84 || trace?.images == true) {
    final normalized = _normalizeLight(luma, w, h);
    trace?.raster('normalized', normalized, w, h);
    if ((result?.confidence ?? 0) < .84) {
      final alternative = _capFragment(
        _lineBoundary(normalized, w, h, trace)?.boundary,
        trace,
      );
      if (alternative != null &&
          alternative.confidence > (result?.confidence ?? 0) + .04) {
        final originalSupport = _boundarySupport(
          alternative.corners
              .map((p) => Offset(p.dx * (w - 1), p.dy * (h - 1)))
              .toList(),
          luma,
          w,
          h,
          minimumCoverage: .48,
          minimumMajority: 8,
          minimumDifference: 5,
        );
        if (originalSupport >= .46) {
          result = (
            corners: alternative.corners,
            confidence: math.min(.86, alternative.confidence),
          );
        } else {
          trace?.reject('normalized boundary lacks original contrast');
        }
      }
      if (confidenceOf(result) == DetectionConfidence.low) {
        final chroma = Uint8List(size);
        var maxChroma = 0;
        for (final pixel in small) {
          final spread =
              (math.max(pixel.r, math.max(pixel.g, pixel.b)) -
                      math.min(pixel.r, math.min(pixel.g, pixel.b)))
                  .round()
                  .clamp(0, 255);
          chroma[pixel.y * w + pixel.x] = spread;
          maxChroma = math.max(maxChroma, spread);
        }
        if (maxChroma >= 14) {
          final colored = _capFragment(
            detectLuminance(chroma, w, h, trace: trace),
            trace,
          );
          if (colored != null &&
              colored.confidence > (result?.confidence ?? 0)) {
            result = colored;
          }
        }
      }
    }
  }
  if (trace != null) {
    trace.selected = result;
    trace.overlay(small);
  }
  return result;
}

Boundary? _capFragment(Boundary? result, DetectionTrace? trace) {
  if (result == null) return null;
  final corners = result.corners;
  final xs = corners.map((point) => point.dx),
      ys = corners.map((point) => point.dy);
  final span = math.max(
    xs.reduce(math.max) - xs.reduce(math.min),
    ys.reduce(math.max) - ys.reduce(math.min),
  );
  if (_area(corners) < .12 && span < .43) {
    trace?.reject('small fragment confidence capped');
    return (corners: corners, confidence: math.min(.50, result.confidence));
  }
  return result;
}

Uint8List _normalizeLight(Uint8List input, int w, int h) {
  final row = w + 1;
  final sum = Int32List(row * (h + 1));
  final radius = math.max(12, math.min(w, h) ~/ 9);
  for (var y = 0; y < h; y++) {
    var running = 0;
    for (var x = 0; x < w; x++) {
      running += input[y * w + x];
      sum[(y + 1) * row + x + 1] = sum[y * row + x + 1] + running;
    }
  }
  final result = Uint8List(input.length);
  for (var y = 0; y < h; y++) {
    final t = math.max(0, y - radius), b = math.min(h, y + radius + 1);
    for (var x = 0; x < w; x++) {
      final l = math.max(0, x - radius), r = math.min(w, x + radius + 1);
      final mean =
          (sum[b * row + r] -
              sum[t * row + r] -
              sum[b * row + l] +
              sum[t * row + l]) ~/
          ((b - t) * (r - l));
      final i = y * w + x;
      result[i] = (input[i] + (112 - mean) * .7).round().clamp(0, 255);
    }
  }
  return result;
}

/// Works on reduced, tightly packed luminance. Corners are normalized to this
/// raster so callers can map them to a preview or an oriented full-size still.
Boundary? detectLuminance(
  Uint8List input,
  int width,
  int height, {
  DetectionTrace? trace,
}) {
  if (width < 24 || height < 24 || input.length != width * height) return null;
  final length = input.length;
  final luma = Uint8List.fromList(input);
  final gradient = Uint8List(length);
  final histogram = Int32List(256);
  final gradients = Int32List(256);
  // Binomial smoothing, then a central difference in each direction.
  for (var y = 1; y < height - 1; y++) {
    for (var x = 1; x < width - 1; x++) {
      final i = y * width + x;
      luma[i] =
          (input[i] * 4 +
              2 *
                  (input[i - 1] +
                      input[i + 1] +
                      input[i - width] +
                      input[i + width]) +
              input[i - width - 1] +
              input[i - width + 1] +
              input[i + width - 1] +
              input[i + width + 1]) ~/
          16;
    }
  }
  for (var y = 2; y < height - 2; y++) {
    for (var x = 2; x < width - 2; x++) {
      final i = y * width + x;
      final value =
          ((luma[i + 1] - luma[i - 1]).abs() +
                  (luma[i + width] - luma[i - width]).abs())
              .clamp(0, 255);
      gradient[i] = value;
      gradients[value]++;
      histogram[luma[i]]++;
    }
  }
  int quantile(Int32List counts, double fraction) {
    final target = (width - 4) * (height - 4) * fraction;
    var accumulated = 0;
    for (var value = 0; value < 255; value++) {
      accumulated += counts[value];
      if (accumulated >= target) return value;
    }
    return 255;
  }

  final threshold = (quantile(gradients, .88) * .65).round().clamp(5, 24);
  final edges = Uint8List(length);
  // A one-pixel bridge joins contours across JPEG noise and weak transitions.
  for (var y = 2; y < height - 2; y++) {
    for (var x = 2; x < width - 2; x++) {
      final i = y * width + x;
      if (gradient[i] < threshold) continue;
      if (trace != null) trace.edges++;
      edges[i] = edges[i - 1] = edges[i + 1] = edges[i - width] =
          edges[i + width] = 1;
    }
  }
  trace?.raster('gradient', gradient, width, height);
  if (trace?.images == true) {
    trace!.raster(
      'morphology',
      Uint8List.fromList(edges.map((p) => p * 255).toList()),
      width,
      height,
    );
  }
  final contourImage = trace?.images == true ? Uint8List(length) : null;

  final queue = Int32List(length);
  Boundary? best;
  var bestScore = 0.0;
  void inspect(Uint8List mask) {
    for (var start = 0; start < length; start++) {
      if (mask[start] != 1) continue;
      var tail = 1;
      var touchesBorder = false;
      queue[0] = start;
      mask[start] = 2;
      final contour = <Offset>[];
      void enqueue(int next) {
        if (mask[next] == 1) {
          mask[next] = 2;
          queue[tail++] = next;
        }
      }

      for (var head = 0; head < tail; head++) {
        final i = queue[head];
        final x = i % width;
        final y = i ~/ width;
        if (x <= 1 || x >= width - 2 || y <= 1 || y >= height - 2) {
          touchesBorder = true;
        }
        // For a filled component, only the horizontal endpoints are needed
        // for its convex hull. For an edge map, this also retains thin strokes.
        if (x == 0 || x == width - 1 || mask[i - 1] == 0 || mask[i + 1] == 0) {
          contour.add(Offset(x.toDouble(), y.toDouble()));
        }
        if (x > 0) enqueue(i - 1);
        if (x + 1 < width) enqueue(i + 1);
        if (y > 0) enqueue(i - width);
        if (y + 1 < height) enqueue(i + width);
      }
      if (touchesBorder ||
          tail < math.min(width, height) * .55 ||
          contour.length < 4) {
        trace?.reject(
          touchesBorder ? 'component touches frame' : 'small component',
        );
        continue;
      }
      if (trace != null) trace.contours++;
      if (contourImage != null) {
        for (final point in contour) {
          contourImage[point.dy.toInt() * width + point.dx.toInt()] = 255;
        }
      }
      final hull = _hull(contour);
      final area = _area(hull);
      final coverage = area / length;
      if (hull.length < 4 || coverage < .065 || coverage > .92) {
        trace?.reject('component area or hull');
        continue;
      }
      while (hull.length > 4) {
        var smallest = double.infinity;
        var remove = 0;
        for (var i = 0; i < hull.length; i++) {
          final loss = _cross(
            hull[(i + hull.length - 1) % hull.length],
            hull[i],
            hull[(i + 1) % hull.length],
          );
          if (loss < smallest) {
            smallest = loss;
            remove = i;
          }
        }
        hull.removeAt(remove);
      }
      final fit = _area(hull) / area;
      if (fit < .83) {
        trace?.reject('component hull fit');
        continue;
      }
      if (trace != null) trace.quadrilaterals++;
      var first = 0;
      for (var i = 1; i < 4; i++) {
        if (hull[i].dx + hull[i].dy < hull[first].dx + hull[first].dy) {
          first = i;
        }
      }
      final corners = List.generate(4, (i) => hull[(first + i) % 4]);
      final normalized = corners
          .map((p) => Offset(p.dx / (width - 1), p.dy / (height - 1)))
          .toList();
      if (!validCrop(normalized)) {
        trace?.reject('component geometry');
        continue;
      }
      final support = _boundarySupport(corners, luma, width, height);
      if (support < .58) {
        trace?.reject('component edge support');
        continue;
      }
      final score = support * .67 + fit * .13 + math.sqrt(coverage) * .20;
      trace?.candidate('component', score, support, normalized);
      if (score > bestScore) {
        bestScore = score;
        best = (corners: normalized, confidence: support);
      }
    }
  }

  inspect(edges);
  if ((best?.confidence ?? 0) >= .88) {
    if (contourImage != null) {
      trace!.raster('contours', contourImage, width, height);
    }
    return best;
  }
  final cuts = {
    for (final percentile in [.25, .5, .75, .90])
      quantile(histogram, percentile),
  };
  for (final cut in cuts) {
    for (final bright in [true, false]) {
      final mask = Uint8List(length);
      for (var i = 0; i < length; i++) {
        if ((luma[i] > cut) == bright) mask[i] = 1;
      }
      inspect(mask);
    }
  }
  if (contourImage != null) {
    trace!.raster('contours', contourImage, width, height);
  }
  return best;
}

double _boundarySupport(
  List<Offset> corners,
  Uint8List luma,
  int width,
  int height, {
  double minimumCoverage = .65,
  int minimumMajority = 11,
  int minimumDifference = 7,
}) {
  double sample(Offset point) =>
      luma[point.dy.round().clamp(0, height - 1) * width +
              point.dx.round().clamp(0, width - 1)]
          .toDouble();
  var weakest = 1.0;
  var average = 0.0;
  for (var side = 0; side < 4; side++) {
    final start = corners[side];
    final end = corners[(side + 1) % 4];
    final edge = end - start;
    final length = edge.distance;
    if (length < 13) return 0;
    final next = corners[(side + 2) % 4] - end;
    final sine =
        (edge.dx * next.dy - edge.dy * next.dx) / (length * next.distance);
    if (sine < .40) return 0;
    final normal = Offset(-edge.dy, edge.dx) / length;
    var positive = 0;
    var negative = 0;
    var combinedContrast = 0.0;
    for (var i = 0; i < 20; i++) {
      final point = start + edge * (.10 + (i + .5) * .80 / 20);
      var transition = 0.0;
      for (var shift = -3; shift <= 3; shift++) {
        final shifted = point + normal * shift.toDouble();
        final difference =
            sample(shifted + normal * 3) - sample(shifted - normal * 3);
        if (difference.abs() > transition.abs()) transition = difference;
      }
      if (transition >= minimumDifference) positive++;
      if (transition <= -minimumDifference) negative++;
      combinedContrast += math.min(1.0, transition.abs() / 20);
    }
    final coverage = (positive + negative) / 20;
    if (coverage < minimumCoverage ||
        math.max(positive, negative) < minimumMajority) {
      return 0;
    }
    final support = coverage * .82 + combinedContrast / 20 * .18;
    weakest = math.min(weakest, support);
    average += support / 4;
  }
  return weakest * .53 + average * .47;
}
