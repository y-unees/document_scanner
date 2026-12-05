import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _protection = MethodChannel('app.scanflow/protection');
const _xrefReadLimit = 64 * 1024;
final _startXref = RegExp(r'(?:^|[\r\n])startxref\s+(\d+)\s+%%EOF\s*$');
final _trailer = RegExp(r'(?:^|[\r\n])trailer\s*(?=<<)');
final _xrefStream = RegExp(r'^\d+\s+\d+\s+obj\s*(<<[\s\S]*?>>)\s*stream\r?\n');
final _xrefType = RegExp(r'/Type\s*/XRef(?=[\s/<>]|$)');
final _pdfComment = RegExp(r'%[^\r\n]*');
final _encryptEntry = RegExp(r'/Encrypt(?:\s+\d+\s+\d+\s+R\b|\s*<<)');

/// Checks whether an empty password opens the PDF, with a byte-level fallback.
Future<bool> isPasswordProtectedPdf(String path) async {
  if (defaultTargetPlatform == TargetPlatform.android) {
    try {
      final result = await _protection.invokeMethod<Object>('inspect', {
        'path': path,
        'current': Uint8List(0),
      });
      if (result is int) {
        if (result == -1) return true;
        if (result >= 0) return false;
      }
    } on PlatformException {
      // Native inspection failed. Check the file's cross-reference data.
    } on MissingPluginException {
      // The native channel may be unavailable.
    }
  }
  return _hasEncryptionEntry(File(path));
}

// Limit reads to the final trailer and the start of its cross-reference data.
Future<bool> _hasEncryptionEntry(File file) async {
  RandomAccessFile? input;
  try {
    input = await file.open();
    final length = await input.length();
    final tailOffset = length > _xrefReadLimit ? length - _xrefReadLimit : 0;
    await input.setPosition(tailOffset);
    final tail = latin1.decode(await input.read(_xrefReadLimit));
    final start = _startXref.firstMatch(tail);
    final offset = int.tryParse(start?.group(1) ?? '');
    if (start == null || offset == null || offset >= tailOffset + start.start) {
      return false;
    }

    await input.setPosition(offset);
    final xref = latin1.decode(await input.read(_xrefReadLimit));
    if (xref.startsWith(RegExp(r'xref\s'))) {
      final beforeStart = tail.substring(0, start.start);
      final trailer = _trailer.allMatches(beforeStart).lastOrNull;
      if (trailer == null) return false;
      final dictionary = beforeStart
          .substring(trailer.end)
          .replaceAll(_pdfComment, '')
          .trimRight();
      return dictionary.endsWith('>>') && _encryptEntry.hasMatch(dictionary);
    }
    final stream = _xrefStream.firstMatch(xref)?.group(1)?.replaceAll(
      _pdfComment,
      '',
    );
    return stream != null &&
        _xrefType.hasMatch(stream) &&
        _encryptEntry.hasMatch(stream);
  } on FileSystemException {
    return false;
  } finally {
    await input?.close();
  }
}
