import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanflow/core/image_processing.dart';
import 'package:scanflow/features/scanner/document_geometry.dart';

const root = 'test/fixtures/document_detection';

List<Offset>? points(Object? data) => (data as List?)
    ?.map(
      (dynamic p) => Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()),
    )
    .toList();
double cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;
double area(List<Offset> polygon) =>
    List.generate(
      polygon.length,
      (i) => cross(polygon[i], polygon[(i + 1) % polygon.length]),
    ).fold(0.0, (a, b) => a + b).abs() /
    2;
double iou(List<Offset> found, List<Offset> expected) {
  var clipped = found;
  for (var i = 0; i < expected.length && clipped.isNotEmpty; i++) {
    final a = expected[i], direction = expected[(i + 1) % expected.length] - a;
    final next = <Offset>[];
    var from = clipped.last;
    var previous = cross(direction, from - a);
    for (final to in clipped) {
      final side = cross(direction, to - a);
      if ((previous >= 0) != (side >= 0)) {
        next.add(from + (to - from) * (previous / (previous - side)));
      }
      if (side >= 0) next.add(to);
      from = to;
      previous = side;
    }
    clipped = next;
  }
  final overlap = area(clipped);
  return overlap / (area(found) + area(expected) - overlap);
}

Map<String, double>? localization(
  List<Offset>? actual,
  List<Offset>? reference,
) {
  if (actual == null || reference == null) return null;
  final error = List.generate(
    4,
    (shift) =>
        List.generate(
          4,
          (i) => (actual[(i + shift) % 4] - reference[i]).distance,
        ).reduce((a, b) => a + b) /
        (4 * math.sqrt2),
  ).reduce(math.min);
  return {'iou': iou(actual, reference), 'cornerErrorDiagonal': error};
}

void main() {
  final cases =
      (jsonDecode(File('$root/reference.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
  final havePhotos = cases.every(
    (row) => File('$root/${row['file']}').existsSync(),
  );
  final skip = havePhotos
      ? null
      : 'Private document detection photographs are missing.';
  const timeout = Timeout(Duration(minutes: 3));

  Future<void> checkPhotographs() async {
    final baseline = {
      for (final row
          in (jsonDecode(File('$root/baseline_1_1.json').readAsStringSync())
                  as List)
              .cast<Map<String, dynamic>>())
        row['name']: row,
    };
    final output = Directory('.dart_tool/detection-qa')
      ..createSync(recursive: true);
    const saveImages = bool.fromEnvironment('SCANFLOW_DIAGNOSTIC_IMAGES');
    const benchmark = bool.fromEnvironment('SCANFLOW_BENCHMARK_PREVIEW');
    final results = <Map<String, Object?>>[];
    for (final row in cases) {
      final source = File('$root/${row['file']}');
      final reference = points(row['corners']);
      final old = baseline[row['file']]!;
      final trace = DetectionTrace(images: saveImages);
      final boundary = inspectDocument(source.path, trace);
      double? retryMs, prepareMs;
      if (benchmark) {
        final watch = Stopwatch()..start();
        final retry = await detectCrop(source.path);
        retryMs = watch.elapsedMicroseconds / 1000;
        watch.reset();
        final prepared = await prepareDocument(
          source.path,
          '${output.path}/preview.jpg',
        );
        prepareMs = watch.elapsedMicroseconds / 1000;
        expect(retry?.corners, boundary?.corners);
        expect(prepared?.corners, boundary?.corners);
      }
      if (saveImages) {
        final folder = Directory(
          '${output.path}/${source.uri.pathSegments.last}',
        )..createSync();
        source.copySync(
          '${folder.path}/original.${source.path.split('.').last}',
        );
        for (final stage in trace.stages.entries) {
          File(
            '${folder.path}/${stage.key}.png',
          ).writeAsBytesSync(img.encodePng(stage.value));
        }
      }
      final metrics = localization(boundary?.corners, reference);
      results.add({
        ...row,
        'before': localization(points(old['corners']), reference),
        'beforeFound': old['corners'] != null,
        'beforeRetryMs': old['retryMs'],
        'beforeOriginalMs': old['directMs'],
        'beforePrepareMs': old['prepareMs'],
        'afterRetryMs': retryMs,
        'afterPrepareMs': prepareMs,
        'after': metrics,
        'trace': trace.toJson(),
      });
      if (boundary != null) {
        expect(validCrop(boundary.corners), isTrue, reason: source.path);
      }
      // ignore: avoid_print
      print(
        '${row['file'].toString().substring(0, 8)} ${row['split']} ${row['kind']}: ${confidenceOf(boundary).name} ${metrics?['iou']?.toStringAsFixed(3) ?? '-'} ${trace.elapsedMilliseconds.toStringAsFixed(1)} ms',
      );
    }
    File(
      '${output.path}/results.json',
    ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
    final good = results.where(
      (row) =>
          row['kind'] == 'document' &&
          ((row['after'] as Map<String, double>?)?['iou'] ?? 0) >= .75,
    );
    expect(good.length, greaterThanOrEqualTo(7));
    final falseSuggestions = results.where(
      (row) =>
          row['kind'] == 'negative' &&
          (row['trace'] as Map<String, Object?>)['status'] != 'low',
    );
    expect(falseSuggestions.length, lessThanOrEqualTo(1));
  }

  test(
    'supplied ScanFlow photographs',
    checkPhotographs,
    skip: skip,
    timeout: timeout,
  );
}
