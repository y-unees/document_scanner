import 'dart:async';

/// Run one preview at a time and retain only the latest pending request.
class LatestPreview<T> {
  ({Future<T> Function() render, Completer<T?> result})? _pending;
  var _running = false;

  Future<T?> submit(Future<T> Function() render) {
    cancelPending();
    final result = Completer<T?>();
    _pending = (render: render, result: result);
    unawaited(_flush());
    return result.future;
  }

  void cancelPending() {
    _pending?.result.complete(null);
    _pending = null;
  }

  Future<void> _flush() async {
    if (_running) return;
    _running = true;
    try {
      while (_pending != null) {
        final request = _pending!;
        _pending = null;
        try {
          request.result.complete(await request.render());
        } catch (error, stack) {
          request.result.completeError(error, stack);
        }
      }
    } finally {
      _running = false;
    }
  }
}
