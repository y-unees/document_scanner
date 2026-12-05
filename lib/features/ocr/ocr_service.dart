import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/image_processing.dart';
import '../../core/models.dart';
import '../../core/workspace.dart';

const _channel = MethodChannel('app.scanflow/ocr');
final ocrServiceProvider = Provider<OcrService>((_) => OcrService());

enum OcrLanguage {
  english('English', 'eng'),
  nepali('Nepali', 'nep'),
  mixed('Nepali + English', 'nep+eng');

  const OcrLanguage(this.label, this.code);
  final String label;
  final String code;
}

typedef OcrInput = ({String path, ScanPage? page});
typedef OcrWord = ({
  String text,
  Rect box,
  int block,
  int line,
  double? confidence,
});

class OcrPage {
  const OcrPage(this.width, this.height, this.text, this.words);
  final int width;
  final int height;
  final String text;
  final List<OcrWord> words;

  factory OcrPage.fromNative(Map<Object?, Object?> response) {
    final width = response['width'];
    final height = response['height'];
    final text = response['text'];
    final rawWords = response['words'];
    if (width is! int ||
        height is! int ||
        width <= 0 ||
        height <= 0 ||
        text is! String ||
        rawWords is! List) {
      throw const FormatException('The text engine returned an invalid page.');
    }
    final words = <OcrWord>[];
    for (final item in rawWords) {
      if (item is! Map) continue;
      final word = item['text'];
      final block = item['block'];
      final line = item['line'];
      final bounds = item['box'];
      if (word is! String ||
          word.trim().isEmpty ||
          block is! int ||
          line is! int ||
          bounds is! List ||
          bounds.length != 4 ||
          bounds.any((coordinate) => coordinate is! int)) {
        continue;
      }
      final box = Rect.fromLTRB(
        (bounds[0] as int).clamp(0, width).toDouble(),
        (bounds[1] as int).clamp(0, height).toDouble(),
        (bounds[2] as int).clamp(0, width).toDouble(),
        (bounds[3] as int).clamp(0, height).toDouble(),
      );
      if (box.isEmpty) continue;
      final confidence = item['confidence'];
      words.add((
        text: word,
        box: box,
        block: block,
        line: line,
        confidence: confidence is num && confidence >= 0 && confidence <= 100
            ? confidence.toDouble()
            : null,
      ));
    }
    return OcrPage(width, height, text.trim(), List.unmodifiable(words));
  }
}

String combineOcrPages(List<OcrPage> pages) {
  if (pages.every((page) => page.text.isEmpty)) return '';
  if (pages.length == 1) return pages.single.text;
  return [
    for (final (index, page) in pages.indexed)
      '--- Page ${index + 1} ---\n${page.text}'.trimRight(),
  ].join('\n\n');
}

class OcrCancelled implements Exception {
  const OcrCancelled();
}

class OcrJob {
  bool _cancelled = false;
  int? _pending;
  bool get cancelled => _cancelled;

  Future<void> cancel() async {
    _cancelled = true;
    try {
      if (_pending case final id?) {
        await _channel.invokeMethod<void>('cancel', {'id': id});
      }
    } on PlatformException {
      // A finished or detached native job still has its late result ignored.
    }
  }

  void check() {
    if (cancelled) throw const OcrCancelled();
  }
}

typedef _CacheKey = (String, int, DateTime, DocumentPreviewKey?, OcrLanguage);

class OcrService {
  static int _next = 0;
  final _cache = <_CacheKey, OcrPage>{};

  Future<OcrPage> recognize(
    OcrInput input,
    OcrLanguage language,
    OcrJob job,
  ) async {
    job.check();
    final stat = await File(input.path).stat();
    final page = input.page;
    final key = (
      input.path,
      stat.size,
      stat.modified,
      page == null ? null : documentPreviewKey(page),
      language,
    );
    job.check();
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return cached;
    }
    final workspace = await Workspace.create();
    try {
      final raster = workspace.nextPath('png');
      await prepareOcrImage(input.path, raster, page: page);
      job.check();
      final id = ++_next;
      final Map<Object?, Object?>? response;
      job._pending = id;
      try {
        response = await _channel.invokeMapMethod<Object?, Object?>(
          'recognize',
          {'id': id, 'path': raster, 'language': language.code},
        );
      } finally {
        job._pending = null;
      }
      job.check();
      if (response == null) {
        throw const FormatException('The text engine did not return a page.');
      }
      final result = OcrPage.fromNative(response);
      _cache[key] = result;
      if (_cache.length > 12) _cache.remove(_cache.keys.first);
      return result;
    } finally {
      await workspace.dispose();
    }
  }
}
