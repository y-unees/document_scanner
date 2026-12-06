import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _files = MethodChannel('app.scanflow/files');
const _xrefReadLimit = 64 * 1024;
final _startXref = RegExp(r'(?:^|[\r\n])startxref\s+(\d+)\s+%%EOF\s*$');
final _trailer = RegExp(r'(?:^|[\r\n])trailer\s*(?=<<)');
final _xrefStream = RegExp(r'^\d+\s+\d+\s+obj\s*(<<[\s\S]*?>>)\s*stream\r?\n');
final _xrefType = RegExp(r'/Type\s*/XRef(?=[\s/<>]|$)');
final _pdfComment = RegExp(r'%[^\r\n]*');
final _encryptEntry = RegExp(r'/Encrypt(?:\s+\d+\s+\d+\s+R\b|\s*<<)');

/// Whether ScanFlow can open a PDF without a password.
enum PdfAccess {
  /// The PDF opens, so it can be previewed and printed.
  readable,

  /// The PDF needs a password or uses unsupported security.
  protected,

  /// The PDF could not be checked, for example because it is damaged.
  unknown,
}

/// Opens the PDF with Android's renderer, then checks its encryption entry.
///
/// Only [PdfAccess.readable] means the file can be previewed or printed.
Future<PdfAccess> checkPdfAccess(String path) async {
  var nativeAvailable = true;
  try {
    final result = await _files.invokeMethod<String>('pdfAccess', {
      'path': path,
    });
    if (result == 'readable') return PdfAccess.readable;
    if (result == 'protected') return PdfAccess.protected;
  } on PlatformException {
    // The renderer could not open the file. Check its encryption entry.
  } on MissingPluginException {
    nativeAvailable = false;
  }
  if (await _hasEncryptionEntry(File(path))) return PdfAccess.protected;
  // Without the Android renderer (desktop development), the viewer reports
  // its own errors.
  return nativeAvailable || defaultTargetPlatform == TargetPlatform.android
      ? PdfAccess.unknown
      : PdfAccess.readable;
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
    final stream = _xrefStream
        .firstMatch(xref)
        ?.group(1)
        ?.replaceAll(_pdfComment, '');
    return stream != null &&
        _xrefType.hasMatch(stream) &&
        _encryptEntry.hasMatch(stream);
  } on FileSystemException {
    return false;
  } finally {
    await input?.close();
  }
}
