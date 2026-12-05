import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/features/scanner/document_geometry.dart';

img.Image texturedBackground() {
  final image = img.Image(width: 480, height: 420);
  final random = Random(7);
  for (final pixel in image) {
    final shade = 48 + random.nextInt(16) + pixel.x ~/ 32;
    pixel.setRgb(shade, shade + 3, shade + 8);
  }
  return image;
}

void main() {
  test('Detects the corners of a rotated page on a textured background', () {
    final image = texturedBackground();
    final corners = [
      img.Point(127, 45),
      img.Point(379, 89),
      img.Point(335, 378),
      img.Point(78, 327),
    ];
    img.fillPolygon(
      image,
      vertices: corners,
      color: img.ColorRgb8(246, 243, 233),
    );
    final detected = detectDocument(image);
    expect(detected, isNotNull);
    expect(validCrop(detected!.corners), isTrue);
    for (final point in corners) {
      final expected = Offset(
        point.x / (image.width - 1),
        point.y / (image.height - 1),
      );
      expect(
        detected.corners
            .map((corner) => (corner - expected).distance)
            .reduce(min),
        lessThan(.035),
        reason: 'Expected a corner near $expected',
      );
    }
  });

  test('Rejects the textured background without a page', () {
    expect(detectDocument(texturedBackground()), isNull);
  });
}
