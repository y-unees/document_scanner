import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter/services.dart';

import '../../core/image_processing.dart';
import '../../core/models.dart';
import '../../core/workspace.dart';
import '../document_library/library_store.dart' show cleanName;

enum ImageTool {
  compress('Compress', 'compressed'),
  resize('Resize', 'resized'),
  convert('Convert', 'converted'),
  metadata('Remove metadata', 'clean');

  const ImageTool(this.label, this.suffix);
  final String label;
  final String suffix;
}

enum UtilityFormat {
  jpeg('JPEG', 'jpg', 'image/jpeg'),
  png('PNG', 'png', 'image/png'),
  webp('WebP', 'webp', 'image/webp');

  const UtilityFormat(this.label, this.extension, this.mime);
  final String label;
  final String extension;
  final String mime;
}

typedef UtilityResult = ({
  String source,
  String path,
  String name,
  int width,
  int height,
  int before,
  int after,
});

typedef UtilityBatch = ({
  List<UtilityResult> results,
  int failed,
  Object? lastError,
});

class ImageWorkCancelled implements Exception {
  const ImageWorkCancelled();
}

String utilityOutputName(
  String original,
  ImageTool tool,
  UtilityFormat format,
  Set<String> used,
) {
  final file = original.split(RegExp(r'[/\\]')).last;
  final base = file.replaceFirst(RegExp(r'\.[^.]+$'), '');
  final stem = String.fromCharCodes(base.runes.take(40));
  for (var index = 1; ; index++) {
    final duplicate = index == 1 ? '' : '-$index';
    final name = cleanName('$stem-${tool.suffix}$duplicate', format.extension);
    if (used.add(name.toLowerCase())) return name;
  }
}

Future<UtilityBatch> processImages(
  List<XFile> images,
  Workspace workspace, {
  required ImageTool tool,
  required UtilityFormat format,
  required int quality,
  ImageResize? resize,
  required bool Function() cancelled,
  required void Function(int) onPage,
}) async {
  const files = MethodChannel('app.scanflow/files');
  final names = <String>{};
  final results = <UtilityResult>[];
  var failed = 0;
  Object? lastError;
  for (final (index, image) in images.indexed) {
    if (cancelled()) throw const ImageWorkCancelled();
    onPage(index + 1);
    final output = File(workspace.nextPath(format.extension));
    final isWebp = format == UtilityFormat.webp;
    final raster = isWebp ? File(workspace.nextPath('png')) : output;
    var kept = false;
    try {
      final before = await image.length();
      final (width, height) = await writeUtilityImage(
        image.path,
        raster.path,
        format: format == UtilityFormat.jpeg
            ? PhotoFormat.jpg
            : PhotoFormat.png,
        quality: quality,
        resize: tool == ImageTool.resize ? resize : null,
      );
      if (cancelled()) throw const ImageWorkCancelled();
      if (isWebp) {
        final encoded = await files.invokeMethod<bool>('encodeWebp', {
          'path': raster.path,
          'destination': output.path,
          'quality': quality,
        });
        if (encoded != true) {
          throw const FormatException('WebP encoding failed.');
        }
      }
      if (cancelled()) throw const ImageWorkCancelled();
      results.add((
        source: image.path,
        path: output.path,
        name: utilityOutputName(image.name, tool, format, names),
        width: width,
        height: height,
        before: before,
        after: await output.length(),
      ));
      kept = true;
    } on ImageWorkCancelled {
      rethrow;
    } catch (error) {
      failed++;
      lastError = error;
    } finally {
      if (isWebp && await raster.exists()) await raster.delete();
      if (!kept && await output.exists()) await output.delete();
    }
  }
  if (cancelled()) throw const ImageWorkCancelled();
  return (results: results, failed: failed, lastError: lastError);
}
