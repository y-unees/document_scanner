import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker;
import 'package:path_provider/path_provider.dart';

import 'image_processing.dart';
import '../features/scanner/document_geometry.dart';
import 'models.dart';
import 'workspace.dart';

export 'package:image_picker/image_picker.dart' show ImageSource;

final gallery = ImagePicker();

typedef ImportedImage = ({String source, String thumbnail, Boundary? boundary});

Future<ImportedImage> copyImage(
  XFile file,
  Workspace workspace, {
  bool detect = false,
}) async {
  final source = workspace.nextPath('source');
  final thumbnail = workspace.nextPath(detect ? 'jpg' : 'png');
  try {
    await file.saveTo(source);
    Boundary? boundary;
    if (detect) {
      boundary = await prepareDocument(source, thumbnail);
    } else {
      await prepareSource(source, thumbnail, detect: false);
    }
    return (source: source, thumbnail: thumbnail, boundary: boundary);
  } catch (_) {
    for (final path in [source, thumbnail]) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
    rethrow;
  } finally {
    await removePickerCache(file);
  }
}

Future<void> removePickerCache(XFile file) async {
  if (!Platform.isAndroid) return;
  try {
    final temporary = await getTemporaryDirectory();
    final cache = await temporary.resolveSymbolicLinks();
    final path = await File(file.path).resolveSymbolicLinks();
    if (path.startsWith('$cache${Platform.pathSeparator}')) {
      await File(path).delete();
    }
  } on FileSystemException catch (error) {
    debugPrint('Picker cache cleanup: ${error.osError?.errorCode}');
  }
}

ScanPage scanPage(ImportedImage image, DocFilter filter) => ScanPage(
  image.source,
  image.thumbnail,
  fullCrop,
  filter,
  suggestion: image.boundary,
);
