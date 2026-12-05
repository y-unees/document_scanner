import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scanflow/core/document_cleanup.dart';
import 'package:scanflow/core/models.dart';
import 'package:scanflow/core/workspace.dart';
import 'package:scanflow/features/document_editor/draft_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('scanflow-drafts-');
    messenger.setMockMethodCallHandler(channel, (_) async => temp.path);
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await temp.delete(recursive: true);
  });

  ScanPage page(String name, DocFilter filter) {
    final source = File('${temp.path}/$name.source')..writeAsStringSync(name);
    final thumb = File('${temp.path}/$name.jpg')
      ..writeAsStringSync('preview-$name');
    return ScanPage(source.path, thumb.path, fullCrop, filter);
  }

  test(
    'published camera roll survives a fresh store in shutter order',
    () async {
      final directory = Directory('${temp.path}/private');
      final draft = DraftStore(directory).startCapture();
      final first = page('first capture', DocFilter.original);
      final second = page('second capture', DocFilter.original);
      await Future.wait([draft.add(first.source), draft.add(second.source)]);
      await File(first.source).delete();
      await File(second.source).delete();
      await File(
        '${directory.path}/${draft.id}/capture-3.jpg.tmp',
      ).writeAsString('interrupted copy');

      final reopened = DraftStore(directory);
      final summary = (await reopened.list()).single;
      expect(summary.unreviewed, isTrue);
      expect(summary.pages, 2);
      final captures = (await reopened.recoverCaptures(summary.id))!;
      expect(captures.map((file) => file.readAsStringSync()), [
        'first capture',
        'second capture',
      ]);
    },
  );

  test(
    'failed promotion preserves raw pages and a successful commit keeps one draft',
    () async {
      final root = Directory('${temp.path}/private');
      final store = DraftStore(root);
      final captured = store.startCapture();
      final original = page('camera image', DocFilter.original);
      await captured.add(original.source);
      final id = captured.id!;
      final journal = store.promoteCapture(id);
      journal.schedule([
        ScanPage(
          'missing.source',
          original.thumbnail,
          fullCrop,
          DocFilter.original,
        ),
      ]);
      await expectLater(journal.flush(), throwsA(isA<FileSystemException>()));
      expect((await store.list()).single.unreviewed, isTrue);
      expect(await store.recoverCaptures(id), hasLength(1));

      journal.schedule([original.edit(turns: 1)]);
      await journal.flush();
      final reopened = DraftStore(root);
      final item = (await reopened.list()).single;
      expect(item.id, id);
      expect(item.unreviewed, isFalse);
      expect(await reopened.recoverCaptures(id), isNull);
      final workspace = await Workspace.create();
      try {
        final restored = await reopened.resume(id, workspace);
        expect(restored.pages.single.turns, 1);
        expect(
          await File(restored.pages.single.source).readAsString(),
          'camera image',
        );
      } finally {
        await workspace.dispose();
      }
    },
  );

  test(
    'explicit camera discard removes only its own unfinished roll',
    () async {
      final store = DraftStore(Directory('${temp.path}/private'));
      final first = store.startCapture();
      final second = store.startCapture();
      final original = page('shared camera fixture', DocFilter.original);
      await first.add(original.source);
      await second.add(original.source);
      await first.discard();
      expect((await store.list()).single.id, second.id);
      expect(await File(original.source).exists(), isTrue);
    },
  );

  test(
    'fresh store restores page order, crop, filter, mask and export settings',
    () async {
      final directory = Directory('${temp.path}/private');
      final journal = DraftStore(directory).start();
      final first = page('first', DocFilter.inkBoost);
      final second = page('second', DocFilter.gray);
      const crop = [
        Offset(.02, .04),
        Offset(.95, .01),
        Offset(.94, .89),
        Offset(.03, .9),
      ];
      final cleanup = CleanupEdit(
        2,
        2,
        Uint8List.fromList([0, 1, 1, 0]),
        [0, 0xfff9f8],
        [
          const CleanupStroke([Offset(.4, .5)], .03),
        ],
      );
      journal.schedule([
        second,
        first.edit(crop: crop, turns: 1).withCleanup(cleanup),
      ]);
      journal.updateExport({
        'name': 'Trip receipts',
        'paper': 'letter',
        'margin': 12,
        'password': 'excluded-test-value',
      });
      await journal.flush();
      await File(first.source).delete();
      await File(second.source).delete();

      final reopened = DraftStore(directory);
      final item = (await reopened.list()).single;
      expect(item.name, 'Trip receipts');
      expect(item.pages, 2);
      final workspace = await Workspace.create();
      final recovered = await reopened.resume(item.id, workspace);
      expect(recovered.pages.map((p) => File(p.source).readAsStringSync()), [
        'second',
        'first',
      ]);
      final restored = recovered.pages.last;
      expect(restored.crop, crop);
      expect(restored.filter, DocFilter.inkBoost);
      expect(restored.turns, 1);
      expect(restored.cleanup!.labels, orderedEquals(cleanup.labels));
      expect(restored.cleanup!.strokes.single.points, [const Offset(.4, .5)]);
      expect(recovered.journal.export, {
        'name': 'Trip receipts',
        'paper': 'letter',
        'margin': 12,
      });

      recovered.journal.schedule([restored, recovered.pages.first]);
      await recovered.journal.flush();
      final secondWorkspace = await Workspace.create();
      final next = await reopened.resume(item.id, secondWorkspace);
      expect(next.pages.map((p) => File(p.source).readAsStringSync()), [
        'first',
        'second',
      ]);
      await next.journal.clear();
      expect(await reopened.list(), isEmpty);
      expect(await File(restored.source).exists(), isTrue);
      await workspace.dispose();
      await secondWorkspace.dispose();
    },
  );

  test(
    'an incomplete write and missing newest page fall back to the previous commit',
    () async {
      final directory = Directory('${temp.path}/private');
      final store = DraftStore(directory);
      final journal = store.start();
      final first = page('first', DocFilter.original);
      journal.schedule([]);
      await journal.flush();
      expect(await directory.exists(), isFalse);
      journal.schedule([first]);
      await journal.flush();
      final id = (await store.list()).single.id;
      final folder = Directory('${directory.path}/$id');
      await File(
        '${folder.path}/snapshot-4.json.tmp',
      ).writeAsString('unfinished');
      await File('${folder.path}/snapshot-3.json').writeAsString('damaged');
      final second = page('second', DocFilter.gray);
      journal.schedule([first, second]);
      await journal.flush();
      expect((await store.list()).single.pages, 2);
      for (final asset in folder.listSync().whereType<Directory>()) {
        final original = File('${asset.path}/original');
        if (await original.readAsString() == 'second') await original.delete();
      }
      final workspace = await Workspace.create();
      final recovered = await store.resume(id, workspace);
      expect(recovered.pages.length, 1);
      expect(await File(recovered.pages.single.source).readAsString(), 'first');
      await store.delete(id);
      expect(await store.list(), isEmpty);
      expect(await File(first.source).exists(), isTrue);
      await workspace.dispose();
    },
  );

  test(
    'prunes removed page copies once both retained snapshots omit them',
    () async {
      final root = Directory('${temp.path}/private');
      final store = DraftStore(root);
      final journal = store.start();
      final first = page('first', DocFilter.original);
      final second = page('second', DocFilter.gray);
      journal.schedule([first, second]);
      await journal.flush();
      final id = (await store.list()).single.id;
      final folder = Directory('${root.path}/$id');
      journal.schedule([second]);
      await journal.flush();
      expect(folder.listSync().whereType<Directory>(), hasLength(2));
      journal.schedule([second.edit(turns: 1)]);
      await journal.flush();
      expect(folder.listSync().whereType<Directory>(), hasLength(1));
      expect(await File(first.source).exists(), isTrue);
    },
  );
}
