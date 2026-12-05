part of 'image_processing.dart';

// Sample the brightest quarter of each tile to estimate the surface under
// the ink. Interpolating tile centers avoids visible tile boundaries.
({int columns, int rows, Float32List samples}) _paperReference(
  img.Image image,
) {
  final proxy = _resize(image, 144);
  final columns = (proxy.width / 12).ceil();
  final rows = (proxy.height / 12).ceil();
  final samples = Float32List(columns * rows * 4);
  final histogram = Int32List(256);
  for (var row = 0; row < rows; row++) {
    final top = row * proxy.height ~/ rows;
    final bottom = (row + 1) * proxy.height ~/ rows;
    for (var col = 0; col < columns; col++) {
      final left = col * proxy.width ~/ columns;
      final right = (col + 1) * proxy.width ~/ columns;
      histogram.fillRange(0, 256, 0);
      for (var y = top; y < bottom; y++) {
        for (var x = left; x < right; x++) {
          histogram[proxy.getPixel(x, y).luminance.round()]++;
        }
      }
      final quota = ((right - left) * (bottom - top) / 4).ceil();
      var threshold = 255;
      var seen = histogram[threshold];
      while (seen < quota && threshold > 0) {
        seen += histogram[--threshold];
      }
      var red = 0.0, green = 0.0, blue = 0.0, light = 0.0;
      var count = 0;
      for (var y = top; y < bottom; y++) {
        for (var x = left; x < right; x++) {
          final pixel = proxy.getPixel(x, y);
          if (pixel.luminance.round() < threshold) continue;
          count++;
          light += pixel.luminance;
          red += pixel.r;
          green += pixel.g;
          blue += pixel.b;
        }
      }
      final offset = (row * columns + col) * 4;
      samples[offset] = light / count;
      samples[offset + 1] = red / count;
      samples[offset + 2] = green / count;
      samples[offset + 3] = blue / count;
    }
  }
  return (columns: columns, rows: rows, samples: samples);
}

({int low, int high, double fraction}) _referencePosition(
  int pixel,
  int edge,
  int tiles,
) {
  final position = ((pixel + .5) / edge * tiles - .5).clamp(0.0, tiles - 1.0);
  final low = position.floor();
  return (
    low: low,
    high: math.min(low + 1, tiles - 1),
    fraction: position - low,
  );
}

img.Image _paperFilter(img.Image image, DocFilter filter) {
  final reference = _paperReference(image);
  final columns = reference.columns;
  final board = filter == DocFilter.whiteboard;
  final channels = board ? 4 : 1;
  final rowSamples = Float32List(columns * 4);
  final positions = List.generate(
    image.width,
    (x) => _referencePosition(x, image.width, columns),
  );
  var previousRow = -1;
  for (final pixel in image) {
    if (pixel.y != previousRow) {
      previousRow = pixel.y;
      final axis = _referencePosition(pixel.y, image.height, reference.rows);
      for (var col = 0; col < columns; col++) {
        for (var channel = 0; channel < channels; channel++) {
          final a = reference.samples[(axis.low * columns + col) * 4 + channel];
          final b =
              reference.samples[(axis.high * columns + col) * 4 + channel];
          rowSamples[col * 4 + channel] = a + (b - a) * axis.fraction;
        }
      }
    }
    final axis = positions[pixel.x];
    double sample(int channel) {
      final a = rowSamples[axis.low * 4 + channel];
      final b = rowSamples[axis.high * 4 + channel];
      return a + (b - a) * axis.fraction;
    }

    final paper = sample(0);
    final ink = pixel.luminance.toDouble();
    if (filter == DocFilter.inkBoost) {
      final deficit = (paper - ink - 6).clamp(0.0, 90.0);
      final shift = deficit * .48 * ((ink - 22) / 105).clamp(0.0, 1.0);
      pixel.setRgb(
        _byte(pixel.r - shift),
        _byte(pixel.g - shift),
        _byte(pixel.b - shift),
      );
      continue;
    }

    final gain = (247 / math.max(100, paper)).clamp(.94, board ? 1.30 : 1.44);
    final normalized = ink * gain;
    if (board) {
      final neutralize = (normalized / 238).clamp(.45, .98);
      int marker(num channel, int color) => _byte(
        normalized +
            (channel - ink - (sample(color) - paper) * neutralize) * 1.08,
      );
      pixel.setRgb(marker(pixel.r, 1), marker(pixel.g, 2), marker(pixel.b, 3));
    } else {
      final chroma = 1 - .72 * ((normalized - 166) / 75).clamp(0.0, 1.0);
      pixel.setRgb(
        _byte(normalized + (pixel.r - ink) * chroma),
        _byte(normalized + (pixel.g - ink) * chroma),
        _byte(normalized + (pixel.b - ink) * chroma),
      );
    }
  }
  return image;
}
