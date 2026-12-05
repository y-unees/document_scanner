part of 'image_processing.dart';

typedef ImageResize = ({int? width, int? height, int? percent, bool locked});

(int, int) utilityDimensions(int width, int height, ImageResize? resize) {
  if (resize == null) return (width, height);
  final (int, int) target;
  if (resize.percent case final percent?) {
    if (percent <= 0 || percent > 1000) {
      throw const FormatException('Enter a percentage from 1 to 1000.');
    }
    target = (
      math.max(1, (width * percent / 100).round()),
      math.max(1, (height * percent / 100).round()),
    );
  } else {
    final w = resize.width ?? 0;
    final h = resize.height ?? 0;
    if (w <= 0 || h <= 0) {
      throw const FormatException('Enter a positive width and height.');
    }
    if (resize.locked) {
      final scale = math.min(w / width, h / height);
      target = (
        math.max(1, (width * scale).round()),
        math.max(1, (height * scale).round()),
      );
    } else {
      target = (w, h);
    }
  }
  if (target.$1 > 8192 ||
      target.$2 > 8192 ||
      target.$1 * target.$2 > 32000000) {
    throw const FormatException(
      'The output must fit within 8192 pixels per edge and 32 megapixels.',
    );
  }
  return target;
}

Future<(int, int)> writeUtilityImage(
  String source,
  String output, {
  required PhotoFormat format,
  required int quality,
  ImageResize? resize,
}) async {
  final buffer = await ImmutableBuffer.fromFilePath(source);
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
  return compute(_writeUtilityImage, (
    source: source,
    output: output,
    format: format,
    quality: quality,
    resize: resize,
  ));
}

(int, int) _writeUtilityImage(
  ({
    String source,
    String output,
    PhotoFormat format,
    int quality,
    ImageResize? resize,
  })
  task,
) {
  var image = _decode(task.source)..iccProfile = null;
  final (width, height) = utilityDimensions(
    image.width,
    image.height,
    task.resize,
  );
  if (width != image.width || height != image.height) {
    image = img.copyResize(
      image,
      width: width,
      height: height,
      interpolation: img.Interpolation.linear,
    );
  }
  final bytes = task.format == PhotoFormat.jpg
      ? img.encodeJpg(
          _whiteBackground(image),
          quality: task.quality.clamp(1, 100),
        )
      : img.encodePng(image, level: 6);
  File(task.output).writeAsBytesSync(bytes, flush: true);
  return (width, height);
}
