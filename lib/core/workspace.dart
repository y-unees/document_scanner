import 'dart:io';

import 'package:path_provider/path_provider.dart';

class Workspace {
  Workspace._(this.directory);
  final Directory directory;
  static final _active = <String>{};
  int _next = 0;

  static Future<Directory> _root() async =>
      Directory('${(await getTemporaryDirectory()).path}/scanflow');

  static Future<Workspace> create() async {
    final root = await (await _root()).create(recursive: true);
    final folder = await root.createTemp('session-');
    _active.add(folder.path);
    return Workspace._(folder);
  }

  String nextPath(String extension) =>
      '${directory.path}/${_next++}.$extension';

  Future<void> dispose() async {
    try {
      for (var attempt = 0; await directory.exists(); attempt++) {
        try {
          await directory.delete(recursive: true);
          break;
        } on FileSystemException catch (error) {
          // A canceled decoder can be releasing its file handle on Windows.
          if (!Platform.isWindows ||
              error.osError?.errorCode != 32 ||
              attempt == 3) {
            rethrow;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
    } finally {
      _active.remove(directory.path);
    }
  }

  static Future<void> clearInactive({Duration? olderThan}) async {
    final root = await _root();
    if (!await root.exists()) return;
    final cutoff = olderThan == null
        ? null
        : DateTime.now().subtract(olderThan);
    await for (final entry in root.list(followLinks: false)) {
      if (_active.contains(entry.path)) continue;
      if (cutoff != null && (await entry.stat()).modified.isAfter(cutoff)) {
        continue;
      }
      await entry.delete(recursive: true);
    }
  }

  static Future<int> cacheSize() async {
    final root = await _root();
    if (!await root.exists()) return 0;
    var total = 0;
    await for (final entry in root.list(recursive: true, followLinks: false)) {
      if (entry is File) total += (await entry.stat()).size;
    }
    return total;
  }
}

String displaySize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
