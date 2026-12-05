import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/core/models.dart';
import 'package:scanflow/features/scanner/crop_screen.dart';
import 'package:scanflow/features/scanner/document_geometry.dart';
import 'package:scanflow/features/scanner/live_boundary.dart';

void main() {
  const page = [
    Offset(.15, .12),
    Offset(.85, .19),
    Offset(.80, .89),
    Offset(.20, .82),
  ];
  const display = Size(480, 360);

  testWidgets(
    'the midpoint receives a drag even when its hit area overlaps corners',
    (tester) async {
      final folder = Directory.systemTemp.createTempSync(
        'scanflow-crop-widget-',
      );
      addTearDown(() => folder.deleteSync(recursive: true));
      final image = File('${folder.path}/image.png');
      image.writeAsBytesSync(img.encodePng(img.Image(width: 80, height: 120)));
      const narrowPage = [
        Offset(.48, .16),
        Offset(.54, .16),
        Offset(.54, .85),
        Offset(.48, .85),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: CropScreen(
            page: ScanPage(
              image.path,
              image.path,
              narrowPage,
              DocFilter.original,
            ),
          ),
        ),
      );
      final midpoint = find.bySemanticsLabel('Top edge midpoint');
      final left = find.bySemanticsLabel('Top left corner');
      final right = find.bySemanticsLabel('Top right corner');
      await tester.runAsync(() async {
        for (
          var attempt = 0;
          attempt < 20 && midpoint.evaluate().isEmpty;
          attempt++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      expect(midpoint, findsOneWidget);
      final originalLeft = tester.getCenter(left);
      final originalRight = tester.getCenter(right);
      await tester.dragFrom(tester.getCenter(midpoint), const Offset(0, 50));
      await tester.pump();
      final leftMoved = tester.getCenter(left) - originalLeft;
      final rightMoved = tester.getCenter(right) - originalRight;
      expect(leftMoved.dy, greaterThan(10));
      expect(rightMoved.dy, closeTo(leftMoved.dy, 1));
      expect(leftMoved.dx, closeTo(0, 1));
    },
  );

  test(
    'camera mapping accounts for centered preview cropping and rotation',
    () {
      final boundary = (corners: page, confidence: .95);
      final result = projectLiveBoundary(
        boundary,
        const Size(650, 480),
        const Size(640, 480),
        1,
      );
      expect(result!.corners.first.dx, closeTo(.88, .001));
      expect(result.corners.first.dy, lessThan(.15));
      final clipped = projectLiveBoundary(
        (
          corners: const [
            Offset.zero,
            Offset(1, 0),
            Offset(1, 1),
            Offset(0, 1),
          ],
          confidence: .99,
        ),
        const Size(650, 480),
        const Size(640, 480),
        0,
      );
      expect(clipped, isNull);
    },
  );

  test(
    'live auto capture requires elapsed stability and resets after frame gaps',
    () {
      final tracker = CaptureStability();
      final boundary = (corners: page, confidence: .95);
      for (final time in [0, 100, 200, 300, 1200, 1510, 1820]) {
        expect(tracker.update(boundary, sampledAtMs: time), isFalse);
      }
      expect(tracker.update(boundary, sampledAtMs: 2130), isTrue);
    },
  );

  test('edge drag moves both vertices perpendicular to a slanted edge', () {
    final moved = moveCropHandle(page, 4, const Offset(23, 37), display);
    final a = moved[0] - page[0];
    final b = moved[1] - page[1];
    expect(a.dx, closeTo(b.dx, 1e-9));
    expect(a.dy, closeTo(b.dy, 1e-9));
    expect(moved.sublist(2), page.sublist(2));
    final edge = page[1] - page[0];
    expect(
      a.dx * edge.dx * 480 * 480 + a.dy * edge.dy * 360 * 360,
      closeTo(0, 1e-7),
    );
    expect(
      cropHandlePosition(moved, 4).dy,
      greaterThan(cropHandlePosition(page, 4).dy),
    );
  });

  test('every handle stops at image bounds or before losing convexity', () {
    for (var i = 0; i < 8; i++) {
      for (final delta in [
        const Offset(2500, 2400),
        const Offset(-2500, -2400),
      ]) {
        final moved = moveCropHandle(page, i, delta, display);
        expect(validCrop(moved), isTrue);
        if (i < 4) {
          for (var j = 0; j < 4; j++) {
            if (j != i) expect(moved[j], page[j]);
          }
        }
      }
    }
  });

  test('rotated midpoint movement maps back to the same source edge', () {
    final visible = page.map((p) => rotateUnit(p, 1)).toList();
    final moved = moveCropHandle(
      visible,
      4,
      const Offset(-35, 5),
      const Size(360, 480),
    );
    final original = moved.map((p) => rotateUnit(p, -1)).toList();
    expect(original.first.dy, greaterThan(page.first.dy));
    expect(original[1].dy, greaterThan(page[1].dy));
    expect(original[2].dx, closeTo(page[2].dx, 1e-9));
    expect(original[3].dy, closeTo(page[3].dy, 1e-9));
    expect(validCrop(original), isTrue);
  });
}
