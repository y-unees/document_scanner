import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/features/scanner/document_geometry.dart';
import 'package:scanflow/features/scanner/live_boundary.dart';

const portrait = [
  Offset(.21, .12),
  Offset(.76, .12),
  Offset(.76, .88),
  Offset(.21, .88),
];
const landscape = [
  Offset(.12, .22),
  Offset(.90, .22),
  Offset(.90, .75),
  Offset(.12, .75),
];
const tilted = [
  Offset(.31, .10),
  Offset(.81, .29),
  Offset(.61, .91),
  Offset(.11, .71),
];
const perspective = [
  Offset(.25, .18),
  Offset(.78, .10),
  Offset(.86, .87),
  Offset(.13, .80),
];
const receipt = [
  Offset(.43, .14),
  Offset(.62, .19),
  Offset(.57, .91),
  Offset(.38, .86),
];

img.Image scene(
  List<Offset>? corners, {
  (int, int, int) paper = (240, 240, 240),
  (int, int, int) desk = (60, 60, 60),
  bool shadow = false,
  bool uneven = false,
  bool clutter = false,
  bool wide = false,
}) {
  final image = img.Image(width: wide ? 304 : 224, height: wide ? 224 : 304);
  final random = math.Random(350);
  for (final pixel in image) {
    final x = pixel.x / (image.width - 1);
    final y = pixel.y / (image.height - 1);
    final p = Offset(x, y);
    final inside =
        corners != null &&
        List.generate(4, (i) {
          final a = corners[i];
          final edge = corners[(i + 1) % 4] - a;
          final position = p - a;
          return edge.dx * position.dy - edge.dy * position.dx;
        }).every((area) => area >= 0);
    final decoration =
        clutter &&
        !inside &&
        ((p - const Offset(.10, .36)).distance < .069 ||
            (p - const Offset(.87, .69)).distance < .086 ||
            (p - const Offset(.73, .95)).distance < .027);
    final text =
        inside &&
        x > .33 &&
        x < .58 &&
        y > .28 &&
        y < .70 &&
        (pixel.y % 13) < 2;
    final (r, g, b) = inside
        ? paper
        : decoration
        ? (115, 137, 89)
        : desk;
    final light =
        (shadow && x + y * .18 > .57 ? -39 : 0) +
        (uneven ? (34 * (x - y)).round() : 0) +
        (text ? -44 : 0) +
        random.nextInt(5) -
        2;
    pixel.setRgb(
      (r + light).clamp(0, 255),
      (g + light).clamp(0, 255),
      (b + light).clamp(0, 255),
    );
  }
  return image;
}

void main() {
  final cases = <String, (List<Offset>, img.Image Function())>{
    'white paper on a dark desk': (portrait, () => scene(portrait)),
    'white paper on a light desk': (
      portrait,
      () => scene(portrait, desk: (225, 225, 225)),
    ),
    'colored paper with similar luminance': (
      portrait,
      () => scene(portrait, paper: (183, 139, 113), desk: (149, 149, 149)),
    ),
    'dark paper on a light desk': (
      portrait,
      () => scene(portrait, paper: (67, 67, 67), desk: (201, 201, 201)),
    ),
    'tilted portrait paper': (tilted, () => scene(tilted)),
    'projectively distorted paper': (perspective, () => scene(perspective)),
    'paper with a cast shadow': (
      perspective,
      () => scene(perspective, shadow: true),
    ),
    'paper with uneven illumination': (
      portrait,
      () => scene(portrait, desk: (212, 212, 212), uneven: true),
    ),
    'paper in a cluttered scene': (tilted, () => scene(tilted, clutter: true)),
    'landscape paper in a landscape raster': (
      landscape,
      () => scene(landscape, wide: true),
    ),
    'narrow receipt': (receipt, () => scene(receipt)),
  };
  for (final entry in cases.entries) {
    test(entry.key, () {
      final (expected, generate) = entry.value;
      final result = detectBoundary(generate());
      expect(result, isNotNull);
      expect(validCrop(result!), isTrue);
      for (final point in expected) {
        expect(
          result
              .map((candidate) => (candidate - point).distance)
              .reduce(math.min),
          lessThan(.048),
        );
      }
    });
  }
  test('retains the whole image for partial and non-document scenes', () {
    const partial = [
      Offset(-.12, .15),
      Offset(.62, .10),
      Offset(.82, .82),
      Offset(-.08, .90),
    ];
    expect(detectBoundary(scene(partial)), isNull);
    expect(detectBoundary(scene(null)), isNull);
    expect(detectBoundary(scene(null, clutter: true, uneven: true)), isNull);
  });

  test(
    'auto capture needs stability and a clear scene before firing again',
    () {
      final tracker = CaptureStability();
      const steady = (corners: portrait, confidence: .94);
      const weak = (corners: portrait, confidence: .76);
      expect(tracker.update(weak), isFalse);
      for (var i = 0; i < 3; i++) {
        expect(tracker.update(steady), isFalse);
      }
      expect(tracker.update(steady), isTrue);
      tracker.captured();
      for (var i = 0; i < 6; i++) {
        expect(tracker.update(steady), isFalse);
      }
      for (var i = 0; i < 3; i++) {
        expect(tracker.update(null), isFalse);
      }
      for (var i = 0; i < 3; i++) {
        expect(tracker.update(steady), isFalse);
      }
      expect(tracker.update(steady), isTrue);
    },
  );

  test('maps normalized points through all sensor rotations and back', () {
    const corner = Offset(.25, .75);
    expect(rotateUnit(corner, 1), const Offset(.25, .25));
    expect(rotateUnit(corner, 2), const Offset(.75, .25));
    expect(rotateUnit(corner, 3), const Offset(.75, .75));
    for (var turns = 0; turns < 4; turns++) {
      expect(rotateUnit(rotateUnit(corner, turns), -turns), corner);
    }
  });
}
