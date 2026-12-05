import 'package:flutter/services.dart';

const _channel = MethodChannel('app.scanflow/files');

Future<bool> saveCopy(String path, String name, String mime) async =>
    await _channel.invokeMethod<bool>('saveCopy', {
      'path': path,
      'name': name,
      'mime': mime,
    }) ??
    false;

Future<Uint8List> renderPdfPage(
  String path,
  int page, {
  int maxEdge = 1400,
}) async => (await _channel.invokeMethod<Uint8List>('renderPdf', {
  'path': path,
  'page': page,
  'maxEdge': maxEdge,
}))!;
