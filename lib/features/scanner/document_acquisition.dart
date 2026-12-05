import 'package:camera/camera.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/media_files.dart';
import '../../core/models.dart';
import '../../core/ui.dart';
import '../../core/workspace.dart';
import '../document_editor/draft_store.dart';
import '../settings/preferences.dart';

class DocumentSession {
  const DocumentSession({
    required this.workspace,
    required this.pages,
    this.importWarning,
    this.draft,
    this.reviewInitialPages = true,
  });
  final Workspace workspace;
  final List<ScanPage> pages;
  final String? importWarning;
  final DraftJournal? draft;
  final bool reviewInitialPages;
}

final documentPickerProvider = Provider<Future<List<XFile>> Function(bool)>(
  (_) =>
      (single) async => single
      ? [?await gallery.pickImage(source: ImageSource.gallery)]
      : gallery.pickMultiImage(),
);

Future<List<XFile>> captureDocument(
  GoRouter router, {
  bool single = false,
  Future<CaptureJournal?>? capture,
}) async {
  final paths = await router.push<List<String>>(
    '/camera?single=$single',
    extra: capture,
  );
  return paths?.map(XFile.new).toList() ?? [];
}

Future<CaptureJournal?> beginCapture(Future<DraftStore> store) async {
  try {
    return (await store).startCapture();
  } catch (error) {
    printDraftError(error);
    return null;
  }
}

typedef PreparedPages = ({
  List<ScanPage> pages,
  int failures,
  Object? lastError,
});

Future<PreparedPages> preparePages(
  List<XFile> files,
  Workspace workspace,
  DocFilter filter,
) async {
  final pages = <ScanPage>[];
  var failures = 0;
  Object? lastError;
  for (final file in files) {
    try {
      final image = await copyImage(file, workspace, detect: true);
      pages.add(scanPage(image, filter));
    } catch (error) {
      failures++;
      lastError = error;
    }
  }
  return (pages: pages, failures: failures, lastError: lastError);
}

String? importFailureMessage(PreparedPages result) {
  if (result.failures == 0) return null;
  final noun = result.failures == 1 ? 'image' : 'images';
  return 'Could not import ${result.failures} $noun. ${errorText(result.lastError!)}';
}

final documentLaunchProvider = NotifierProvider<DocumentLauncher, bool>(
  DocumentLauncher.new,
);

/// Serializes primary-navigation launches across Home and the bottom action.
class DocumentLauncher extends Notifier<bool> {
  @override
  bool build() => false;

  Future<void> open(
    BuildContext context, {
    bool camera = false,
    List<XFile>? recovered,
    String? captureId,
  }) async {
    if (state) return;
    final router = GoRouter.of(context);
    final origin = router.routerDelegate.currentConfiguration.uri;
    state = true;
    Workspace? pending;
    bool stillAtOrigin() =>
        context.mounted &&
        router.routerDelegate.currentConfiguration.uri == origin;
    try {
      final List<XFile> files;
      if (captureId != null) {
        final store = await ref.read(draftStoreProvider.future);
        final captures = await store.recoverCaptures(captureId);
        if (captures == null) {
          throw const FormatException(
            'These captured pages could not be recovered.',
          );
        }
        files = captures.map((file) => XFile(file.path)).toList();
      } else if (recovered != null) {
        files = recovered;
      } else if (camera) {
        final capture = beginCapture(ref.read(draftStoreProvider.future));
        files = await captureDocument(router, capture: capture);
        if (files.isNotEmpty) captureId = (await capture)?.id;
      } else {
        files = await ref.read(documentPickerProvider)(false);
      }
      if (!stillAtOrigin() || files.isEmpty) return;
      final defaults = await ref.read(preferencesProvider.future);
      pending = await Workspace.create();
      final result = await preparePages(files, pending, defaults.filter);
      if (!context.mounted || !stillAtOrigin()) return;
      var warning = importFailureMessage(result);
      if (result.pages.isEmpty || (captureId != null && result.failures != 0)) {
        if (warning != null) message(context, warning);
        return;
      }
      DraftJournal? draft;
      try {
        final store = await ref.read(draftStoreProvider.future);
        draft = captureId == null
            ? store.start()
            : store.promoteCapture(captureId);
        draft.schedule(result.pages);
        await draft.flush();
      } catch (error) {
        printDraftError(error);
        warning = [
          ?warning,
          'Draft autosave is unavailable for now.',
        ].join(' ');
      }
      if (!context.mounted || !stillAtOrigin()) return;
      ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
      final editor = router.push<void>(
        '/edit',
        extra: DocumentSession(
          workspace: pending,
          pages: result.pages,
          importWarning: warning,
          draft: draft,
        ),
      );
      // The editor releases its workspace when its route is disposed.
      pending = null;
      await editor;
    } catch (error) {
      if (context.mounted && stillAtOrigin()) {
        message(
          context,
          'Could not open the image source. ${errorText(error)}',
        );
      }
    } finally {
      try {
        await pending?.dispose();
      } catch (error) {
        debugPrint('Session cleanup: $error');
      }
      if (ref.mounted) state = false;
    }
  }

  Future<void> resume(BuildContext context, String id) async {
    if (state) return;
    final router = GoRouter.of(context);
    final origin = router.routerDelegate.currentConfiguration.uri;
    state = true;
    Workspace? workspace;
    try {
      final store = await ref.read(draftStoreProvider.future);
      workspace = await Workspace.create();
      final result = await store.resume(id, workspace);
      if (!context.mounted ||
          router.routerDelegate.currentConfiguration.uri != origin) {
        return;
      }
      final editor = router.push<void>(
        '/edit',
        extra: DocumentSession(
          workspace: workspace,
          pages: result.pages,
          draft: result.journal,
          reviewInitialPages: false,
        ),
      );
      workspace = null;
      await editor;
    } catch (error) {
      if (context.mounted) {
        message(context, 'Could not reopen this draft. ${errorText(error)}');
      }
    } finally {
      try {
        await workspace?.dispose();
      } catch (error) {
        printDraftError(error);
      }
      if (ref.mounted) state = false;
    }
  }
}
