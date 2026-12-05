import 'dart:math' as math;
import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';

import 'document_geometry.dart';

typedef LumaFrame = ({Uint8List bytes, int width, int height});

LumaFrame? sampleFrame(CameraImage frame) {
  if (frame.format.group != ImageFormatGroup.yuv420 || frame.planes.isEmpty) {
    return null;
  }
  final plane = frame.planes.first;
  final stride = plane.bytesPerPixel ?? 1;
  if ((frame.height - 1) * plane.bytesPerRow + (frame.width - 1) * stride >=
      plane.bytes.length) {
    return null;
  }
  final scale = math.min(1.0, 256 / math.max(frame.width, frame.height));
  final width = (frame.width * scale).round();
  final height = (frame.height * scale).round();
  final bytes = Uint8List(width * height);
  final columns = List.generate(
    width,
    (x) => (x * (frame.width - 1) / math.max(1, width - 1)).round() * stride,
  );
  for (var y = 0; y < height; y++) {
    final row =
        (y * (frame.height - 1) / math.max(1, height - 1)).round() *
        plane.bytesPerRow;
    for (var x = 0; x < width; x++) {
      bytes[y * width + x] = plane.bytes[row + columns[x]];
    }
  }
  return (bytes: bytes, width: width, height: height);
}

Boundary? analyzeFrame(LumaFrame frame) =>
    detectLiveBoundary(frame.bytes, frame.width, frame.height);

class LiveFrameWorker {
  LiveFrameWorker._(this._isolate, this._input);
  final Isolate _isolate;
  final SendPort _input;
  ReceivePort? _reply;
  Completer<Boundary?>? _pending;
  var _closed = false;

  static Future<LiveFrameWorker> start() async {
    final handshake = ReceivePort();
    try {
      final isolate = await Isolate.spawn(_loop, handshake.sendPort);
      return LiveFrameWorker._(isolate, await handshake.first as SendPort);
    } finally {
      handshake.close();
    }
  }

  static void _loop(SendPort handshake) {
    final inbox = ReceivePort();
    handshake.send(inbox.sendPort);
    inbox.listen((dynamic request) {
      final (message, width, height, reply) =
          request as (TransferableTypedData, int, int, SendPort);
      try {
        reply.send(
          analyzeFrame((
            bytes: message.materialize().asUint8List(),
            width: width,
            height: height,
          )),
        );
      } catch (error) {
        reply.send(error.toString());
      }
    });
  }

  Future<Boundary?> analyze(LumaFrame frame) {
    if (_closed || _pending != null) return Future.value();
    final reply = _reply = ReceivePort();
    final pending = _pending = Completer<Boundary?>();
    reply.listen((dynamic value) {
      _reply = null;
      _pending = null;
      reply.close();
      if (value is String) {
        pending.completeError(StateError(value));
      } else {
        pending.complete(value as Boundary?);
      }
    });
    _input.send((
      TransferableTypedData.fromList([frame.bytes]),
      frame.width,
      frame.height,
      reply.sendPort,
    ));
    return pending.future;
  }

  void close() {
    _closed = true;
    _isolate.kill(priority: Isolate.immediate);
    _reply?.close();
    _pending?.complete(null);
    _pending = null;
    _reply = null;
  }
}

Offset rotateUnit(Offset p, int turns) => switch (turns % 4) {
  1 => Offset(1 - p.dy, p.dx),
  2 => Offset(1 - p.dx, 1 - p.dy),
  3 => Offset(p.dy, 1 - p.dx),
  _ => p,
};

/// Maps an analysis raster into the centered preview viewport.
Boundary? projectLiveBoundary(
  Boundary? boundary,
  Size frame,
  Size preview,
  int turns,
) {
  if (boundary == null || frame.isEmpty || preview.isEmpty) return null;
  Size oriented(Size size) =>
      turns.isEven ? size : Size(size.height, size.width);
  final input = oriented(frame), target = oriented(preview);
  final scale = math.max(
    target.width / input.width,
    target.height / input.height,
  );
  final xScale = input.width * scale / target.width;
  final yScale = input.height * scale / target.height;
  final corners = boundary.corners.map((corner) {
    final point = rotateUnit(corner, turns);
    return Offset(.5 + (point.dx - .5) * xScale, .5 + (point.dy - .5) * yScale);
  }).toList();
  if (!validCrop(corners)) return null;
  return (corners: corners, confidence: boundary.confidence);
}

class CaptureStability {
  List<Offset>? corners;
  int _stable = 0;
  int _missing = 0;
  int? _stableSince;
  int? _lastSample;
  bool _latched = false;
  bool get waitingForNextPage => _latched;

  bool update(Boundary? boundary, {int? sampledAtMs}) {
    final previousSample = _lastSample;
    if (sampledAtMs != null &&
        previousSample != null &&
        sampledAtMs - previousSample > 750) {
      _stable = 0;
      _stableSince = null;
    }
    _lastSample = sampledAtMs;
    if (boundary == null ||
        boundary.confidence < .65 ||
        !validCrop(boundary.corners)) {
      _stable = 0;
      _stableSince = null;
      if (++_missing >= 2) corners = null;
      if (_missing >= 3) _latched = false;
      return false;
    }
    _missing = 0;
    final previous = corners;
    final raw = boundary.corners;
    var nearestShift = 0;
    if (previous != null) {
      var error = double.infinity;
      for (var shift = 0; shift < 4; shift++) {
        final score = List.generate(
          4,
          (i) => (previous[i] - raw[(i + shift) % 4]).distanceSquared,
        ).reduce((a, b) => a + b);
        if (score < error) {
          nearestShift = shift;
          error = score;
        }
      }
    }
    final incoming = List.generate(4, (i) => raw[(i + nearestShift) % 4]);
    final stationary =
        previous != null &&
        List.generate(
          4,
          (i) => (previous[i] - incoming[i]).distance,
        ).every((distance) => distance < .032);
    corners = stationary
        ? List.generate(4, (i) => Offset.lerp(previous[i], incoming[i], .38)!)
        : incoming;
    _stable = boundary.confidence < .88
        ? 0
        : stationary
        ? _stable + 1
        : 1;
    if (_stable <= 1) _stableSince = sampledAtMs;
    final since = _stableSince;
    final enoughTime =
        sampledAtMs == null || (since != null && sampledAtMs - since >= 900);
    return !_latched && _stable >= 4 && enoughTime;
  }

  void captured() {
    _latched = true;
    _stable = 0;
    _missing = 0;
  }

  void resetTracking() {
    corners = null;
    _stable = _missing = 0;
    _stableSince = _lastSample = null;
  }
}
