part of 'image_processing.dart';

const editorPreviewEdge = 1200;
const filterThumbnailEdge = 180;
const _filterVersion = 2;

typedef PreviewGeometry = (String, String, String, int, int?);
typedef DocumentPreviewKey = (PreviewGeometry, int, int, DocFilter?);

DocumentPreviewKey documentPreviewKey(
  ScanPage page, {
  bool thumbnails = false,
}) => (
  (
    page.source,
    page.thumbnail,
    page.crop.map((corner) => '${corner.dx},${corner.dy}').join(';'),
    page.turns % 4,
    page.cleanup?.revision,
  ),
  thumbnails ? filterThumbnailEdge : editorPreviewEdge,
  _filterVersion,
  thumbnails ? null : page.filter,
);

/// One editor session owns this worker. Only the two most recently used
/// rectified RGB images are kept resident. Filter passes work on copies.
class DocumentPreviewWorker {
  final _messages = ReceivePort();
  final _ready = Completer<SendPort>();
  final _pending = <int, Completer<Object>>{};
  Isolate? _isolate;
  var _next = 0;
  var _closed = false;

  DocumentPreviewWorker() {
    _messages.listen(_receive);
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final isolate = await Isolate.spawn(
        _previewWorker,
        _messages.sendPort,
        onExit: _messages.sendPort,
        onError: _messages.sendPort,
        debugName: 'ScanFlow document previews',
      );
      if (_closed) {
        isolate.kill();
      } else {
        _isolate = isolate;
      }
    } catch (error, stack) {
      _stop(error, stack);
    }
  }

  void _receive(dynamic message) {
    if (message is SendPort) {
      _ready.complete(message);
    } else if (message is (int, Object?, String?)) {
      final (id, value, error) = message;
      final request = _pending.remove(id);
      if (error != null) {
        request?.completeError(FormatException(error));
      } else {
        request?.complete(value!);
      }
    } else {
      _stop(StateError('The document preview worker stopped.'));
    }
  }

  Future<T> _request<T>(ScanPage page, List<DocFilter>? thumbnails) async {
    final port = await _ready.future;
    if (_closed) throw StateError('The document preview worker is closed.');
    final id = _next++;
    final result = _pending[id] = Completer<Object>();
    port.send((id, page, thumbnails));
    return (await result.future) as T;
  }

  Future<Uint8List> render(ScanPage page) => _request(page, null);
  Future<Map<DocFilter, Uint8List>> thumbnails(
    ScanPage page, {
    List<DocFilter> filters = DocFilter.values,
  }) => _request(page, filters);

  void close() => _stop(StateError('The document preview worker is closed.'));

  void _stop(Object error, [StackTrace? stack]) {
    if (_closed) return;
    _closed = true;
    _isolate?.kill(priority: Isolate.immediate);
    _messages.close();
    if (!_ready.isCompleted) _ready.completeError(error, stack);
    for (final request in _pending.values) {
      request.completeError(error, stack);
    }
    _pending.clear();
  }
}

void _previewWorker(SendPort reply) {
  final inbox = ReceivePort();
  final bases = <PreviewGeometry, img.Image>{};
  reply.send(inbox.sendPort);
  inbox.listen((dynamic message) {
    final (id, page, thumbnails) = message as (int, ScanPage, List<DocFilter>?);
    try {
      final key = documentPreviewKey(page).$1;
      final base =
          bases.remove(key) ??
          _documentBase(page, editorPreviewEdge, preview: true);
      bases[key] = base;
      if (bases.length > 2) bases.remove(bases.keys.first);
      Uint8List encode(img.Image image, DocFilter filter, int quality) =>
          img.encodeJpg(
            _documentFilter(
              filter == DocFilter.original ? image : img.Image.from(image),
              filter,
            ),
            quality: quality,
          );
      if (thumbnails != null) {
        final small = _resize(base, filterThumbnailEdge);
        reply.send((
          id,
          <DocFilter, Uint8List>{
            for (final filter in thumbnails) filter: encode(small, filter, 78),
          },
          null,
        ));
      } else {
        reply.send((id, encode(base, page.filter, 84), null));
      }
    } catch (error) {
      reply.send((
        id,
        null,
        error is FormatException ? error.message : error.toString(),
      ));
    }
  });
}
