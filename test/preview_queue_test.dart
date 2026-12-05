import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:scanflow/core/latest_preview.dart';
import 'package:scanflow/features/scanner/live_boundary.dart';

void main() {
  test(
    'preview queue serializes work and skips obsolete pending edits',
    () async {
      final queue = LatestPreview<int>();
      final running = Completer<int>();
      final first = queue.submit(() => running.future);
      final skipped = queue.submit(() async => 2);
      var startedLatest = false;
      final latest = queue.submit(() async {
        startedLatest = true;
        return 3;
      });
      expect(await skipped, isNull);
      expect(startedLatest, isFalse);
      running.complete(1);
      expect(await first, 1);
      expect(await latest, 3);
    },
  );
  test('live worker analyzes luminance and drops concurrent frames', () async {
    const width = 112, height = 144;
    final bytes = Uint8List(width * height)..fillRange(0, width * height, 45);
    for (var y = 18; y < 123; y++) {
      bytes.fillRange(y * width + 21, y * width + 94, 235);
    }
    final worker = await LiveFrameWorker.start();
    addTearDown(worker.close);
    final frame = (bytes: bytes, width: width, height: height);
    final detection = worker.analyze(frame);
    expect(await worker.analyze(frame), isNull);
    final boundary = await detection;
    expect(boundary?.confidence, greaterThanOrEqualTo(.88));
    expect(boundary!.corners.first.dx, closeTo(21 / 111, .04));
  });
}
