import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/document_cleanup.dart';
import '../../core/models.dart';
import '../../core/workspace.dart';
import '../scanner/document_geometry.dart' show validCrop;

final draftStoreProvider = FutureProvider<DraftStore>((ref) async {
  final directory = await getApplicationSupportDirectory();
  final store = DraftStore(Directory('${directory.path}/scan-drafts'));
  if (ref.mounted) ref.onDispose(() => unawaited(store._changes.close()));
  return store;
});

final draftsProvider = StreamProvider<List<DraftSummary>>((ref) async* {
  final store = await ref.watch(draftStoreProvider.future);
  if (!ref.mounted) return;
  final updates = StreamIterator(store._changes.stream);
  ref.onDispose(() => unawaited(updates.cancel()));
  var next = updates.moveNext();
  yield await store.list();
  while (await next) {
    next = updates.moveNext();
    yield await store.list();
  }
});

typedef DraftSummary = ({
  String id,
  DateTime modified,
  int pages,
  String? name,
  bool unreviewed,
});
typedef _Asset = ({String id, ScanPage page});
typedef _Snapshot = ({
  DateTime created,
  DraftSummary summary,
  int generation,
  List<_Asset> assets,
  Map<String, Object?> export,
});

String _name(String path) => path.split(RegExp(r'[/\\]')).last;
final _draftName = RegExp(r'^draft-[A-Za-z0-9_-]+$');
final _assetName = RegExp(r'^page-[A-Za-z0-9_-]+$');
final _manifestName = RegExp(r'^snapshot-(\d+)\.json$');
final _captureName = RegExp(r'^capture-(\d+)\.jpg$');

Map<String, Object?> _exportMetadata(Map<String, Object?> source) {
  final margin = source['margin'];
  return {
    for (final field in ['name', 'paper', 'quality', 'orientation'])
      if (source[field] is String) field: source[field],
    if (margin is num && margin.isFinite && margin >= 0 && margin <= 24)
      'margin': margin,
    if (source['searchable'] is bool) 'searchable': source['searchable'],
  };
}

Future<List<DraftSummary>> _listDrafts(String root) =>
    DraftStore(Directory(root))._list();

class DraftStore {
  DraftStore(this.root);
  final Directory root;
  final _changes = StreamController<void>.broadcast();

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  DraftJournal start() => DraftJournal._(this);

  CaptureJournal startCapture() => CaptureJournal._(this);

  Future<List<File>?> recoverCaptures(String id) async {
    final folder = _folder(id);
    if (await _latest(folder) != null) return null;
    final captures = await _captures(folder);
    return captures.isEmpty ? null : captures;
  }

  DraftJournal promoteCapture(String id) => start().._folder = _folder(id);

  Future<List<DraftSummary>> list() => compute(_listDrafts, root.path);

  Future<List<DraftSummary>> _list() async {
    if (!await root.exists()) return [];
    final drafts = <DraftSummary>[];
    await for (final folder in root.list(followLinks: false)) {
      if (folder is! Directory || !_draftName.hasMatch(_name(folder.path))) {
        continue;
      }
      final snapshot = await _latest(folder);
      if (snapshot != null) {
        drafts.add(snapshot.summary);
      } else {
        final captures = await _captures(folder);
        if (captures.isNotEmpty) {
          try {
            drafts.add((
              id: _name(folder.path),
              modified: await captures.last.lastModified(),
              pages: captures.length,
              name: null,
              unreviewed: true,
            ));
          } on FileSystemException {
            // Discard can retire a roll during a list refresh.
          }
        }
      }
    }
    return drafts..sort((a, b) => b.modified.compareTo(a.modified));
  }

  Future<({List<ScanPage> pages, DraftJournal journal})> resume(
    String id,
    Workspace workspace,
  ) async {
    final folder = _folder(id);
    final snapshot = await _latest(folder);
    if (snapshot == null) {
      throw const FormatException('This draft could not be recovered.');
    }
    final journal = start()
      .._folder = folder
      .._created = snapshot.created
      .._generation = snapshot.generation
      .._export = snapshot.export;
    final pages = <ScanPage>[];
    for (final asset in snapshot.assets) {
      final page = asset.page;
      final source = await File(page.source).copy(workspace.nextPath('source'));
      final thumbnail = await File(
        page.thumbnail,
      ).copy(workspace.nextPath('jpg'));
      journal._files[source.path] = asset.id;
      pages.add(
        ScanPage(
          source.path,
          thumbnail.path,
          page.crop,
          page.filter,
          turns: page.turns,
          suggestion: page.suggestion,
          cleanup: page.cleanup,
        ),
      );
    }
    journal._lastPages = pages.toList();
    return (pages: pages, journal: journal);
  }

  Future<void> delete(String id) async {
    final folder = _folder(id);
    if (await FileSystemEntity.type(folder.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return;
    }
    final retired = await folder.rename('${root.path}/.discarded-$id');
    _notify();
    try {
      await retired.delete(recursive: true);
    } on FileSystemException catch (error) {
      printDraftError(error);
    }
  }

  Directory _folder(String id) {
    if (!_draftName.hasMatch(id)) {
      throw const FormatException('Invalid draft identity.');
    }
    return Directory('${root.path}/$id');
  }

  Future<_Snapshot?> _latest(Directory folder) async {
    if (await FileSystemEntity.type(folder.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return null;
    }
    for (final entry in await _manifests(folder)) {
      try {
        final json =
            jsonDecode(await entry.file.readAsString()) as Map<String, dynamic>;
        if (json['schema'] != 1) continue;
        final assets = <_Asset>[];
        for (final row
            in (json['pages'] as List).cast<Map<String, dynamic>>()) {
          final asset = _decodePage(folder, row);
          if (!await File(asset.page.source).exists() ||
              !await File(asset.page.thumbnail).exists()) {
            throw const FormatException('Missing draft page.');
          }
          assets.add(asset);
        }
        if (assets.isEmpty) continue;
        final export = _exportMetadata(
          (json['export'] as Map<String, dynamic>?) ?? {},
        );
        return (
          created: DateTime.parse(json['created'] as String),
          summary: (
            id: _name(folder.path),
            pages: assets.length,
            modified: DateTime.parse(json['modified'] as String),
            name: export['name'] as String?,
            unreviewed: false,
          ),
          generation: entry.generation,
          assets: assets,
          export: export,
        );
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      } on FileSystemException {
        continue;
      }
    }
    return null;
  }
}

Future<List<File>> _captures(Directory folder) async {
  if (await FileSystemEntity.type(folder.path, followLinks: false) !=
      FileSystemEntityType.directory) {
    return [];
  }
  final indexed = <({int index, File file})>[];
  try {
    await for (final entry in folder.list(followLinks: false)) {
      final index = int.tryParse(
        _captureName.firstMatch(_name(entry.path))?.group(1) ?? '',
      );
      if (entry is File && index != null) {
        indexed.add((index: index, file: entry));
      }
    }
  } on FileSystemException {
    if (await folder.exists()) rethrow;
    return [];
  }
  indexed.sort((a, b) => a.index.compareTo(b.index));
  return indexed.map((entry) => entry.file).toList();
}

class CaptureJournal {
  CaptureJournal._(this._store);
  final DraftStore _store;
  Future<Directory>? _opening;
  Directory? _folder;
  int _next = 0;

  String? get id => _folder == null ? null : _name(_folder!.path);

  Future<Directory> _createFolder() async {
    final root = await _store.root.create(recursive: true);
    return root.createTemp('draft-');
  }

  Future<String> add(String source) async {
    final index = ++_next;
    final opening = _opening ??= _createFolder();
    final Directory folder;
    try {
      folder = _folder ??= await opening;
    } catch (_) {
      if (identical(_opening, opening)) _opening = null;
      rethrow;
    }
    final path = '${folder.path}/capture-$index.jpg';
    final staging = File('$path.tmp');
    try {
      await _durableCopy(source, staging.path);
      await staging.rename(path);
      _store._notify();
      return path;
    } finally {
      try {
        if (await staging.exists()) await staging.delete();
      } on FileSystemException {
        // Staging is never shown as a recoverable capture.
      }
    }
  }

  Future<void> discard() async {
    final id = this.id;
    if (id != null) await _store.delete(id);
  }
}

Future<List<({File file, int generation})>> _manifests(Directory folder) async {
  final result = <({File file, int generation})>[];
  try {
    await for (final item in folder.list(followLinks: false)) {
      if (item is! File) continue;
      final number = int.tryParse(
        _manifestName.firstMatch(_name(item.path))?.group(1) ?? '',
      );
      if (number != null) result.add((file: item, generation: number));
    }
  } on FileSystemException {
    if (await folder.exists()) rethrow;
    return [];
  }
  return result..sort((a, b) => b.generation.compareTo(a.generation));
}

class DraftJournal {
  DraftJournal._(this.store);
  final DraftStore store;
  Directory? _folder;
  DateTime _created = DateTime.now().toUtc();
  int _generation = 0;
  Map<String, Object?> _export = {};
  final _files = <String, String>{};
  List<ScanPage>? _lastPages;
  List<ScanPage>? _pending;
  Future<void> _tail = Future.value();
  Timer? _debounce;

  Map<String, Object?> get export => Map.unmodifiable(_export);

  void schedule(List<ScanPage> pages) {
    final previous = _lastPages;
    if (previous != null &&
        previous.length == pages.length &&
        Iterable<int>.generate(
          pages.length,
        ).every((i) => identical(previous[i], pages[i]))) {
      return;
    }
    _lastPages = _pending = List.of(pages);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(flush().catchError((Object error) => printDraftError(error)));
    });
  }

  void updateExport(Map<String, Object?> values) {
    _export = _exportMetadata(values);
    final pages = _lastPages;
    if (pages == null) return;
    _lastPages = null;
    schedule(pages);
  }

  Future<void> flush() {
    _debounce?.cancel();
    final pages = _pending;
    if (pages == null) return _tail;
    _pending = null;
    final export = _export;
    return _enqueue(() async {
      try {
        await _commit(pages, export);
      } catch (_) {
        if (_pending == null) _lastPages = null;
        rethrow;
      }
    });
  }

  Future<void> clear() {
    _debounce?.cancel();
    _pending = null;
    return _enqueue(_delete);
  }

  Future<void> _enqueue(Future<void> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _delete() async {
    final folder = _folder;
    if (folder != null) {
      await store.delete(_name(folder.path));
      _folder = null;
      _generation = 0;
      _created = DateTime.now().toUtc();
      _files.clear();
    }
  }

  Future<void> _commit(
    List<ScanPage> pages,
    Map<String, Object?> export,
  ) async {
    if (pages.isEmpty) {
      await _delete();
      return;
    }
    final folder = _folder ??= await (await store.root.create(
      recursive: true,
    )).createTemp('draft-');
    final data = <Map<String, Object?>>[];
    for (final page in pages) {
      var id = _files[page.source];
      if (id == null) {
        final asset = await folder.createTemp('page-');
        await _durableCopy(page.source, '${asset.path}/original');
        await _durableCopy(page.thumbnail, '${asset.path}/preview.jpg');
        id = _files[page.source] = _name(asset.path);
      }
      data.add(_encodePage(page, id));
    }
    final manifests = await _manifests(folder);
    final previous = _generation;
    final generation =
        (manifests.isEmpty ? previous : manifests.first.generation) + 1;
    final file = File('${folder.path}/snapshot-$generation.json');
    final staging = await File('${file.path}.tmp').writeAsString(
      jsonEncode({
        'schema': 1,
        'created': _created.toIso8601String(),
        'modified': DateTime.now().toUtc().toIso8601String(),
        'export': export,
        'pages': data,
      }),
      flush: true,
    );
    await staging.rename(file.path);
    _generation = generation;
    store._notify();
    try {
      for (final capture in await _captures(folder)) {
        await capture.delete();
      }
    } on FileSystemException {
      // The editor snapshot takes precedence over raw copies.
    }
    for (final obsolete in manifests.where(
      (item) => item.generation != previous,
    )) {
      try {
        await obsolete.file.delete();
      } on FileSystemException {
        // The published snapshot remains valid if pruning fails.
      }
    }
    final keep = data.map((row) => row['id'] as String).toSet();
    final fallback = manifests
        .where((item) => item.generation == previous)
        .firstOrNull;
    try {
      if (fallback != null) {
        final json =
            jsonDecode(await fallback.file.readAsString())
                as Map<String, dynamic>;
        keep.addAll(
          (json['pages'] as List).cast<Map<String, dynamic>>().map(
            (row) => row['id'] as String,
          ),
        );
      }
      await for (final asset in folder.list(followLinks: false)) {
        final id = _name(asset.path);
        if (asset is Directory &&
            _assetName.hasMatch(id) &&
            !keep.contains(id)) {
          _files.removeWhere((_, value) => value == id);
          await asset.delete(recursive: true);
        }
      }
    } on FormatException {
      // Keep assets when the older manifest cannot be read safely.
    } on TypeError {
      // Keep assets when the older manifest cannot be read safely.
    } on FileSystemException {
      // Cleanup can be retried after the next successful save.
    }
  }
}

Future<void> _durableCopy(String source, String path) async {
  final copy = await File(source).copy(path);
  final handle = await copy.open(mode: FileMode.append);
  try {
    await handle.flush();
  } finally {
    await handle.close();
  }
}

// Draft paths, names and file contents are intentionally excluded from logs.
void printDraftError(Object error) {
  // The existing snapshot stays recoverable if autosave fails.
  debugPrint('ScanFlow draft operation failed (${error.runtimeType}).');
}

List<List<double>> _points(List<Offset> points) => [
  for (final point in points) [point.dx, point.dy],
];

List<Offset> _offsets(Object? raw) => [
  for (final pair in (raw as List).cast<List>())
    if (pair.length == 2 && pair[0] is num && pair[1] is num)
      Offset((pair[0] as num).toDouble(), (pair[1] as num).toDouble()),
];

Map<String, Object?> _encodePage(ScanPage page, String id) {
  final cleanup = page.cleanup;
  final suggestion = page.suggestion;
  return {
    'id': id,
    'crop': _points(page.crop),
    'turns': page.turns,
    'filter': page.filter.name,
    if (suggestion != null)
      'suggestion': {
        'corners': _points(suggestion.corners),
        'confidence': suggestion.confidence,
      },
    if (cleanup != null)
      'cleanup': {
        'width': cleanup.width,
        'height': cleanup.height,
        'mask': base64Encode(cleanup.labels),
        'colors': cleanup.colors,
        'strokes': [
          for (final stroke in cleanup.strokes)
            {
              'points': _points(stroke.points),
              'radius': stroke.radius,
              'erase': stroke.erase,
            },
        ],
      },
  };
}

_Asset _decodePage(Directory folder, Map<String, dynamic> row) {
  final id = row['id'] as String;
  final crop = _offsets(row['crop']);
  final turns = row['turns'] as int;
  final filter = DocFilter.values.asNameMap()[row['filter']];
  if (!_assetName.hasMatch(id) ||
      !validCrop(crop) ||
      filter == null ||
      turns < 0 ||
      turns > 3) {
    throw const FormatException('Invalid draft page.');
  }
  final cleanup = row['cleanup'] as Map<String, dynamic>?;
  final suggestion = row['suggestion'] as Map<String, dynamic>?;
  final corners = suggestion == null ? null : _offsets(suggestion['corners']);
  final path = '${folder.path}/$id';
  return (
    id: id,
    page: ScanPage(
      '$path/original',
      '$path/preview.jpg',
      crop,
      filter,
      turns: turns,
      suggestion: corners == null || !validCrop(corners)
          ? null
          : (
              corners: corners,
              confidence: (suggestion!['confidence'] as num).toDouble(),
            ),
      cleanup: cleanup == null ? null : _decodeCleanup(cleanup),
    ),
  );
}

CleanupEdit _decodeCleanup(Map<String, dynamic> row) {
  final width = row['width'] as int;
  final height = row['height'] as int;
  final labels = base64Decode(row['mask'] as String);
  final colors = List<int>.from(row['colors'] as List);
  if (width < 1 ||
      height < 1 ||
      width > 700 ||
      height > 700 ||
      labels.length != width * height ||
      colors.isEmpty ||
      labels.any((label) => label >= colors.length)) {
    throw const FormatException('Invalid draft cleanup mask.');
  }
  final strokes = [
    for (final stroke in (row['strokes'] as List).cast<Map<String, dynamic>>())
      CleanupStroke(
        _offsets(stroke['points']),
        (stroke['radius'] as num).toDouble(),
        erase: stroke['erase'] as bool,
      ),
  ];
  return CleanupEdit(width, height, labels, colors, strokes);
}
