import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../features/scanner/document_geometry.dart';
import 'models.dart';
import 'document_cleanup.dart';

part 'document_preview_worker.dart';
part 'document_filters.dart';
part 'subject_cutout.dart';
part 'image_utilities.dart';

img.Image _decode(String path, [DetectionTrace? trace]) {
  final decoded = img.decodeImage(File(path).readAsBytesSync());
  if (decoded == null) {
    throw const FormatException(
      'This image is unreadable. Choose a JPEG, PNG, or WebP image.',
    );
  }
  final orientation = decoded.exif.imageIfd.orientation ?? 1;
  if (trace != null) {
    trace.originalWidth = decoded.width;
    trace.originalHeight = decoded.height;
    trace.exifOrientation = orientation;
  }
  final oriented = orientation == 1 ? decoded : img.bakeOrientation(decoded);
  oriented.exif = img.ExifData();
  oriented.textData = null;
  if (oriented.format == img.Format.uint8 &&
      !oriented.hasPalette &&
      oriented.numFrames == 1 &&
      (oriented.numChannels == 3 || oriented.numChannels == 4)) {
    return oriented;
  }
  return oriented.convert(
    format: img.Format.uint8,
    numChannels: oriented.hasAlpha ? 4 : 3,
    noAnimation: true,
  );
}

img.Image _resize(img.Image image, int? maxEdge) {
  final edge = math.max(image.width, image.height);
  if (maxEdge == null || edge <= maxEdge) return image;
  final scale = maxEdge / edge;
  return img.copyResize(
    image,
    width: math.max(1, (image.width * scale).round()),
    height: math.max(1, (image.height * scale).round()),
    interpolation: img.Interpolation.average,
  );
}

img.Image _whiteBackground(img.Image image) {
  if (!image.hasAlpha) return image;
  final rgb = img.Image(
    width: image.width,
    height: image.height,
    numChannels: 3,
  );
  for (final pixel in image) {
    final alpha = pixel.aNormalized;
    final white = 255 * (1 - alpha);
    rgb.setPixelRgb(
      pixel.x,
      pixel.y,
      (pixel.r * alpha + white).round(),
      (pixel.g * alpha + white).round(),
      (pixel.b * alpha + white).round(),
    );
  }
  return rgb;
}

Future<List<Offset>?> prepareSource(
  String path,
  String thumbnail, {
  required bool detect,
}) async => (await compute(_prepareSource, (
  source: path,
  thumbnail: thumbnail,
  detect: detect,
  jpeg: false,
)))?.corners;

Future<Boundary?> prepareDocument(String source, String thumbnail) => compute(
  _prepareSource,
  (source: source, thumbnail: thumbnail, detect: true, jpeg: true),
);

Boundary? _prepareSource(
  ({String source, String thumbnail, bool detect, bool jpeg}) task,
) {
  final trace = _debugTrace();
  final watch = Stopwatch()..start();
  try {
    final original = _decode(task.source, trace);
    final small = _resize(original, 1000);
    File(task.thumbnail).writeAsBytesSync(
      task.jpeg
          ? img.encodeJpg(_whiteBackground(small), quality: 88)
          : img.encodePng(small, level: 3),
    );
    return task.detect ? _detectImage(original, trace) : null;
  } catch (error) {
    if (trace != null) trace.exception = error.toString();
    rethrow;
  } finally {
    if (task.detect) _logTrace(trace, watch);
  }
}

Future<Boundary?> detectCrop(String originalPath) =>
    compute(_detectCrop, originalPath);

Boundary? _detectCrop(String path) {
  final trace = _debugTrace();
  final watch = Stopwatch()..start();
  try {
    return _detectImage(_decode(path, trace), trace);
  } catch (error) {
    if (trace != null) trace.exception = error.toString();
    rethrow;
  } finally {
    _logTrace(trace, watch);
  }
}

Boundary? _detectImage(img.Image image, DetectionTrace? trace) {
  final reduced = _whiteBackground(_resize(image, detectionEdge));
  return detectDocument(reduced, trace: trace);
}

DetectionTrace? _debugTrace() =>
    kDebugMode && const bool.fromEnvironment('SCANFLOW_DETECTION_TRACE')
    ? DetectionTrace()
    : null;

void _logTrace(DetectionTrace? trace, Stopwatch watch) {
  if (trace == null) return;
  trace.elapsedMilliseconds = watch.elapsedMicroseconds / 1000;
  debugPrint('ScanFlow detection ${jsonEncode(trace.toJson())}');
}

/// Runs the same original-image path as Auto Detect while collecting timings
/// and optional development artifacts.
Boundary? inspectDocument(String path, DetectionTrace trace) {
  final watch = Stopwatch()..start();
  try {
    return _detectImage(_decode(path, trace), trace);
  } catch (error) {
    trace.exception = error.toString();
    rethrow;
  } finally {
    trace.elapsedMilliseconds = watch.elapsedMicroseconds / 1000;
  }
}

Future<Uint8List> documentPreview(ScanPage page, {int maxEdge = 1200}) =>
    compute(_documentPreview, (page: page, edge: maxEdge));

Future<void> prepareOcrImage(
  String path,
  String output, {
  ScanPage? page,
}) async {
  final buffer = await ImmutableBuffer.fromFilePath(path);
  try {
    final descriptor = await ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width * descriptor.height > 32000000) {
        throw const FormatException(
          'Choose an image of 32 megapixels or less.',
        );
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
  await compute(_writeOcrImage, (path: path, output: output, page: page));
}

void _writeOcrImage(({String path, String output, ScanPage? page}) input) {
  const edge = 2500;
  final page = input.page;
  final image = page == null
      ? _whiteBackground(_resize(_decode(input.path), edge))
      : renderDocument(page, edge);
  File(input.output).writeAsBytesSync(img.encodePng(image, level: 1));
}

Future<Map<DocFilter, Uint8List>> filterPreviews(ScanPage page) =>
    compute(_filterPreviews, page);

Map<DocFilter, Uint8List> _filterPreviews(ScanPage page) {
  final base = renderDocument(
    page.edit(filter: DocFilter.original),
    180,
    preview: true,
  );
  return {
    for (final filter in DocFilter.values)
      filter: img.encodeJpg(
        _documentFilter(img.Image.from(base), filter),
        quality: 78,
      ),
  };
}

Uint8List _documentPreview(({ScanPage page, int edge}) task) =>
    Uint8List.fromList(
      img.encodeJpg(
        renderDocument(task.page, task.edge, preview: true),
        quality: 84,
      ),
    );

img.Image renderDocument(ScanPage page, int? maxEdge, {bool preview = false}) {
  return _documentFilter(
    _documentBase(page, maxEdge, preview: preview),
    page.filter,
  );
}

img.Image _rectifiedPage(ScanPage page, int? maxEdge, {required bool preview}) {
  var image = _whiteBackground(
    _resize(
      _decode(preview ? page.thumbnail : page.source),
      preview ? maxEdge : null,
    ),
  );
  if (!listEquals(page.crop, fullCrop)) image = rectify(image, page.crop);
  return image;
}

img.Image _documentBase(ScanPage page, int? maxEdge, {required bool preview}) {
  var image = _rectifiedPage(page, maxEdge, preview: preview);
  applyCleanup(image, page.cleanup);
  if (page.turns % 4 != 0) {
    image = img.copyRotate(image, angle: (page.turns % 4) * 90);
  }
  return _resize(image, maxEdge);
}

Future<CleanupEdit?> previewCleanup(
  ScanPage page,
  List<CleanupStroke> strokes,
) => compute((task) {
  final original = _whiteBackground(_resize(_decode(task.page.source), 1100));
  final flat = listEquals(task.page.crop, fullCrop)
      ? original
      : rectify(original, task.page.crop);
  return planCleanup(_resize(flat, 700), task.strokes);
}, (page: page, strokes: strokes));

int _byte(num value) => value.round().clamp(0, 255);

img.Image _documentFilter(img.Image source, DocFilter filter) {
  switch (filter) {
    case DocFilter.original:
      return source;
    case DocFilter.color:
      return img.adjustColor(
        source,
        contrast: 1.15,
        saturation: 1.08,
        brightness: 1.025,
      );
    case DocFilter.gray:
      return img.grayscale(source);
    case DocFilter.contrast:
      return img.adjustColor(img.grayscale(source), contrast: 1.38);
    case DocFilter.cleanPaper:
    case DocFilter.inkBoost:
    case DocFilter.whiteboard:
      return _paperFilter(source, filter);
    case DocFilter.binary:
    case DocFilter.shadow:
      final background = img.gaussianBlur(
        img.grayscale(img.Image.from(_resize(source, 220), noAnimation: true)),
        radius: 8,
      );
      for (final pixel in source) {
        final light = background
            .getPixelInterpolate(
              pixel.x * (background.width - 1) / math.max(1, source.width - 1),
              pixel.y *
                  (background.height - 1) /
                  math.max(1, source.height - 1),
              interpolation: img.Interpolation.linear,
            )
            .luminance;
        if (filter == DocFilter.binary) {
          final value = pixel.luminance < math.max(40, light * .84) ? 0 : 255;
          pixel.setRgb(value, value, value);
        } else {
          final gain = (232 / math.max(110, light)).clamp(1.0, 1.8);
          pixel.setRgb(
            _byte(pixel.r * gain),
            _byte(pixel.g * gain),
            _byte(pixel.b * gain),
          );
        }
      }
      return source;
  }
}

typedef PhotoEdits = ({Map<Adjustment, double> values, bool automatic});

Future<Uint8List> photoPreview(String thumbnail, PhotoEdits edits) =>
    compute(_photoPreview, (source: thumbnail, edits: edits));

Uint8List _photoPreview(({String source, PhotoEdits edits}) task) =>
    img.encodePng(_enhance(_decode(task.source), task.edits), level: 2);

Future<void> exportPhoto(
  String source,
  String destination,
  PhotoEdits edits,
  PhotoFormat format,
) => compute(_exportPhoto, (
  source: source,
  destination: destination,
  edits: edits,
  format: format,
));

void _exportPhoto(
  ({String source, String destination, PhotoEdits edits, PhotoFormat format})
  task,
) {
  final enhanced = _enhance(_decode(task.source), task.edits);
  final bytes = task.format == PhotoFormat.png
      ? img.encodePng(enhanced)
      : img.encodeJpg(_whiteBackground(enhanced), quality: 95);
  File(task.destination).writeAsBytesSync(bytes, flush: true);
}

img.Image _enhance(img.Image source, PhotoEdits edits) {
  double amount(Adjustment adjustment) => edits.values[adjustment] ?? 0;
  var exposure = amount(Adjustment.exposure);
  var contrast = 1 + amount(Adjustment.contrast) * .5;
  var saturation = 1 + amount(Adjustment.saturation) * .75;
  if (edits.automatic) {
    final small = _resize(source, 100);
    var sum = 0.0;
    var weight = 0.0;
    for (final pixel in small) {
      sum += pixel.luminanceNormalized * pixel.aNormalized;
      weight += pixel.aNormalized;
    }
    if (weight > 0) {
      final mean = math.max(.04, sum / weight);
      exposure += (math.log(.52 / mean) / math.ln2).clamp(-.35, .35);
    }
    contrast += .06;
    saturation += .07;
  }
  final noise = amount(Adjustment.noise);
  final sharpness = amount(Adjustment.sharpness);
  if (noise > 0 || sharpness > 0) {
    final blurred = img.gaussianBlur(
      img.Image.from(source, noAnimation: true),
      radius: 2,
    );
    for (final pixel in source) {
      final soft = blurred.getPixel(pixel.x, pixel.y);
      int tune(num original, num smooth) {
        final detail = original - smooth;
        // Reduce smoothing across strong edges to retain detail.
        final denoise = noise * (1 - (detail.abs() / 45).clamp(0, 1));
        return _byte(original + detail * (sharpness * 1.1 - denoise * .88));
      }

      pixel.setRgb(
        tune(pixel.r, soft.r),
        tune(pixel.g, soft.g),
        tune(pixel.b, soft.b),
      );
    }
  }
  if (contrast != 1 || saturation != 1) {
    source = img.adjustColor(
      source,
      contrast: contrast,
      saturation: saturation,
    );
  }
  final light = amount(Adjustment.brightness) * 35;
  final gain = math.pow(2, exposure);
  if (light != 0 || gain != 1) {
    for (final pixel in source) {
      pixel.setRgb(
        _byte(pixel.r * gain + light),
        _byte(pixel.g * gain + light),
        _byte(pixel.b * gain + light),
      );
    }
  }
  return source;
}
