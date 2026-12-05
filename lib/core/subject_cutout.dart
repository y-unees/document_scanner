part of 'image_processing.dart';

const subjectModelEdge = 320;
const cutoutExportEdge = 4096;
const _maxCutoutPixels = 32000000;

typedef SubjectImage = ({
  Uint8List original,
  Uint8List rgb,
  int width,
  int height,
});

Future<SubjectImage> prepareSubjectImage(String path) async {
  final buffer = await ImmutableBuffer.fromFilePath(path);
  try {
    final descriptor = await ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width * descriptor.height > _maxCutoutPixels) {
        throw const FormatException('Choose a photo of 32 megapixels or less.');
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
  return compute(_prepareSubject, path);
}

SubjectImage _prepareSubject(String path) {
  final preview = _resize(_decode(path), 1000);
  // The original U²-Net test transform stretches the image to a square.
  // The same transform is inverted when compositing the mask.
  final input = _whiteBackground(
    img.copyResize(
      preview,
      width: subjectModelEdge,
      height: subjectModelEdge,
      interpolation: img.Interpolation.linear,
    ),
  );
  return (
    original: img.encodePng(preview, level: 3),
    rgb: input.getBytes(order: img.ChannelOrder.rgb),
    width: preview.width,
    height: preview.height,
  );
}

typedef SubjectBackground = ({int? color, String? path, bool blur});

Future<Uint8List> renderSubjectPreview(
  Uint8List preview,
  Uint8List alpha, {
  SubjectBackground? background,
  int feather = 0,
}) => compute(_subjectPreview, (
  image: preview,
  alpha: alpha,
  background: background,
  feather: feather,
));

Uint8List _subjectPreview(
  ({
    Uint8List image,
    Uint8List alpha,
    SubjectBackground? background,
    int feather,
  })
  task,
) => img.encodePng(
  _composeSubject(
    img.decodePng(task.image)!,
    task.alpha,
    task.background,
    task.feather,
  ),
  level: 3,
);

Future<void> exportSubjectPng(
  String source,
  String destination,
  Uint8List alpha, {
  SubjectBackground? background,
  int feather = 0,
}) => compute(_exportSubject, (
  source: source,
  destination: destination,
  alpha: alpha,
  background: background,
  feather: feather,
));

void _exportSubject(
  ({
    String source,
    String destination,
    Uint8List alpha,
    SubjectBackground? background,
    int feather,
  })
  task,
) {
  final output = _composeSubject(
    _resize(_decode(task.source), cutoutExportEdge),
    task.alpha,
    task.background,
    task.feather,
  );
  File(
    task.destination,
  ).writeAsBytesSync(img.encodePng(output, level: 3), flush: true);
}

img.Image _composeSubject(
  img.Image source,
  Uint8List alpha,
  SubjectBackground? background,
  int feather,
) {
  img.Image? backdrop;
  if (background?.color case final color?) {
    backdrop = img.Image(width: source.width, height: source.height);
    img.fill(
      backdrop,
      color: img.ColorRgb8(
        (color >> 16) & 255,
        (color >> 8) & 255,
        color & 255,
      ),
    );
  } else if (background?.path case final path?) {
    final replacement = _decode(path);
    final ratio = source.width / source.height;
    final cropWidth = (replacement.height * ratio).round().clamp(
      1,
      replacement.width,
    );
    final cropHeight = (replacement.width / ratio).round().clamp(
      1,
      replacement.height,
    );
    backdrop = img.copyResize(
      _whiteBackground(
        img.copyCrop(
          replacement,
          x: (replacement.width - cropWidth) ~/ 2,
          y: (replacement.height - cropHeight) ~/ 2,
          width: cropWidth,
          height: cropHeight,
        ),
      ),
      width: source.width,
      height: source.height,
      interpolation: img.Interpolation.linear,
    );
  } else if (background?.blur == true) {
    backdrop = img.copyResize(
      img.gaussianBlur(_whiteBackground(_resize(source, 256)), radius: 8),
      width: source.width,
      height: source.height,
      interpolation: img.Interpolation.linear,
    );
  }
  final foreground = applySubjectMask(source, alpha, feather: feather);
  return backdrop == null
      ? foreground
      : img.compositeImage(backdrop, foreground);
}

/// Resamples the mask over the oriented image and multiplies existing alpha.
img.Image applySubjectMask(
  img.Image image,
  Uint8List alpha, {
  int feather = 0,
}) {
  if (alpha.length != subjectModelEdge * subjectModelEdge) {
    throw const FormatException('The foreground mask has an unexpected size.');
  }
  var plane = img.Image.fromBytes(
    width: subjectModelEdge,
    height: subjectModelEdge,
    bytes: alpha.buffer,
    bytesOffset: alpha.offsetInBytes,
    numChannels: 1,
  );
  if (feather > 0) plane = img.gaussianBlur(plane, radius: feather);
  final mask = img.copyResize(
    plane,
    width: image.width,
    height: image.height,
    interpolation: img.Interpolation.linear,
  );
  final rgba = image.numChannels == 4 ? image : image.convert(numChannels: 4);
  for (final pixel in rgba) {
    final opacity = (pixel.a * mask.getPixel(pixel.x, pixel.y).r / 255).round();
    if (opacity == 0) {
      pixel.setRgba(0, 0, 0, 0);
    } else {
      pixel.a = opacity;
    }
  }
  return rgba;
}
