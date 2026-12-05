import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

final libraryProvider =
    AsyncNotifierProvider<LibraryController, List<LibraryItem>>(
      LibraryController.new,
    );

final libraryDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) =>
      () async =>
          Directory('${(await getApplicationSupportDirectory()).path}/library'),
);

String cleanName(String value, String extension) {
  final trimmed = value.trim().replaceAll(
    RegExp(r'[<>:"/\\|?*\x00-\x1f]'),
    '_',
  );
  final suffix = '.$extension';
  final stem = trimmed.toLowerCase().endsWith(suffix)
      ? trimmed.substring(0, trimmed.length - suffix.length)
      : trimmed;
  final safe = stem.replaceAll(RegExp(r'^[ .]+|[ .]+$'), '');
  return '${safe.isEmpty ? 'Untitled' : String.fromCharCodes(safe.runes.take(60))}$suffix';
}

class LibraryItem {
  const LibraryItem(
    this.folder,
    this.name,
    this.extension,
    this.created,
    this.pages,
    this.bytes,
  );
  final Directory folder;
  final String name;
  final String extension;
  final DateTime created;
  final int? pages;
  final int bytes;
  bool get isPdf => extension == 'pdf';
  File get file => File('${folder.path}/document.$extension');
  File get metadata => File('${folder.path}/metadata.json');

  Map<String, Object?> toJson() => {
    'name': name,
    'extension': extension,
    'created': created.toUtc().toIso8601String(),
    'pages': pages,
  };
}

class LibraryController extends AsyncNotifier<List<LibraryItem>> {
  Future<Directory> _root() async =>
      (await ref.read(libraryDirectoryProvider)()).create(recursive: true);

  @override
  Future<List<LibraryItem>> build() async {
    final items = <LibraryItem>[];
    await for (final entry in (await _root()).list(followLinks: false)) {
      if (entry is! Directory ||
          entry.path.split(Platform.pathSeparator).last.startsWith('.')) {
        continue;
      }
      try {
        final data =
            jsonDecode(await File('${entry.path}/metadata.json').readAsString())
                as Map<String, dynamic>;
        final extension = data['extension'] as String;
        if (!['pdf', 'jpg', 'png'].contains(extension)) continue;
        final file = File('${entry.path}/document.$extension');
        if (!await file.exists()) continue;
        items.add(
          LibraryItem(
            entry,
            data['name'] as String,
            extension,
            DateTime.parse(data['created'] as String).toLocal(),
            data['pages'] as int?,
            await file.length(),
          ),
        );
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    return items..sort((a, b) => b.created.compareTo(a.created));
  }

  Future<LibraryItem> save(
    File source,
    String name,
    String extension, {
    int? pages,
  }) async {
    final root = await _root();
    final staging = await root.createTemp('.pending-');
    final id = staging.path.split(Platform.pathSeparator).last.substring(9);
    final folder = Directory('${root.path}/$id');
    final item = LibraryItem(
      staging,
      cleanName(name, extension),
      extension,
      DateTime.now(),
      pages,
      await source.length(),
    );
    try {
      final copy = await source.copy(item.file.path);
      final handle = await copy.open(mode: FileMode.append);
      try {
        await handle.flush();
      } finally {
        await handle.close();
      }
      await item.metadata.writeAsString(jsonEncode(item.toJson()), flush: true);
      await staging.rename(folder.path);
    } catch (_) {
      if (await staging.exists()) await staging.delete(recursive: true);
      rethrow;
    }
    ref.invalidateSelf();
    return LibraryItem(
      folder,
      item.name,
      extension,
      item.created,
      pages,
      item.bytes,
    );
  }

  Future<LibraryItem> rename(LibraryItem item, String name) async {
    final updated = LibraryItem(
      item.folder,
      cleanName(name, item.extension),
      item.extension,
      item.created,
      item.pages,
      item.bytes,
    );
    final pending = File('${item.metadata.path}.pending');
    await pending.writeAsString(jsonEncode(updated.toJson()), flush: true);
    await pending.rename(item.metadata.path);
    ref.invalidateSelf();
    return updated;
  }

  Future<void> delete(LibraryItem item) async {
    final root = await _root();
    final trash = Directory(
      '${root.path}/.trash-${DateTime.now().microsecondsSinceEpoch}',
    );
    await item.folder.rename(trash.path);
    ref.invalidateSelf();
    await trash.delete(recursive: true);
  }
}
