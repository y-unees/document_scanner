import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/image_processing.dart';
import '../../core/latest_preview.dart';
import '../../core/models.dart';
import '../../core/ui.dart';
import '../scanner/document_acquisition.dart';
import '../settings/preferences.dart';
import '../pdf_export/export_screen.dart';
import 'document_viewport.dart';
import 'draft_store.dart';
import 'preview_waveform.dart';
import 'smart_eraser_screen.dart';

enum _PageAction { erase, delete }

const _pageTileWidth = 68.0;

class _FilterThumbnails {
  _FilterThumbnails(this.page, this.key, this.images);

  final ScanPage page;
  final DocumentPreviewKey key;
  final Map<DocFilter, Uint8List> images;
  final futures = <DocFilter, Future<Uint8List?>>{};
  final pending = <DocFilter, Completer<Uint8List?>>{};

  void cancelPending() {
    for (final result in pending.values) {
      result.complete(null);
    }
    pending.clear();
  }
}

class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({required this.session, super.key});
  final DocumentSession session;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  late final _pages = List<ScanPage>.of(widget.session.pages);
  var _index = 0;
  var _busy = true;
  Future<Uint8List?>? _preview;
  final _pageScroll = ScrollController();
  DocumentPreviewWorker? _worker;
  DocumentPreviewWorker get _renderer => _worker ??= DocumentPreviewWorker();
  final _previews = LatestPreview<Uint8List>();
  final _cachedPreviews = <DocumentPreviewKey, Uint8List>{};
  final _filterCache = <DocumentPreviewKey, Map<DocFilter, Uint8List>>{};
  _FilterThumbnails? _thumbnails;
  var _renderingThumbnails = false;
  AppLifecycleListener? _draftLifecycle;

  @override
  void initState() {
    super.initState();
    if (widget.session.draft != null) {
      _draftLifecycle = AppLifecycleListener(
        onInactive: () {
          unawaited(widget.session.draft!.flush().catchError(printDraftError));
        },
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_reviewInitialPages());
    });
  }

  void _revealSelectedPage() {
    if (!mounted || !_pageScroll.hasClients) return;
    final position = _pageScroll.position;
    if (!position.hasContentDimensions) return;
    final start = _index * _pageTileWidth;
    final end = start + _pageTileWidth;
    if (start >= position.pixels &&
        end <= position.pixels + position.viewportDimension) {
      return;
    }
    final offset =
        (start < position.pixels ? start : end - position.viewportDimension)
            .clamp(position.minScrollExtent, position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      _pageScroll.jumpTo(offset);
    } else {
      unawaited(
        _pageScroll.animateTo(
          offset,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  void _step(int delta, String source) {
    if (_busy || _pages.isEmpty || source != _pages[_index].source) return;
    final target = _index + delta;
    if (target >= 0 && target < _pages.length) _select(target);
  }

  Future<ScanPage?> _review(ScanPage page) =>
      context.push<ScanPage>('/crop?review=true', extra: page);

  Future<void> _reviewInitialPages() async {
    try {
      if (widget.session.reviewInitialPages) {
        for (var index = 0; mounted && index < _pages.length; index++) {
          final reviewed = await _review(_pages[index]);
          if (!mounted || reviewed == null) break;
          _pages[index] = reviewed;
          widget.session.draft?.schedule(_pages);
        }
      }
      if (mounted) {
        _select(0);
        final warning = widget.session.importWarning;
        if (warning != null) message(context, warning);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _acquire({required bool camera, bool replace = false}) async {
    if (_busy) return;
    final router = GoRouter.of(context);
    setState(() => _busy = true);
    try {
      final roll = camera
          ? beginCapture(ref.read(draftStoreProvider.future))
          : null;
      final files = camera
          ? await captureDocument(router, single: replace, capture: roll)
          : await ref.read(documentPickerProvider)(replace);
      if (!mounted || files.isEmpty) return;
      final capture = await roll;
      if (!mounted) return;
      final defaults = await ref.read(preferencesProvider.future);
      final result = await preparePages(
        files,
        widget.session.workspace,
        replace ? _pages[_index].filter : defaults.filter,
      );
      if (!mounted) return;
      if (result.pages.isNotEmpty) {
        ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
      }
      final firstIndex = replace ? _index : _pages.length;
      var confirmed = false;
      for (final incoming in result.pages) {
        if (!mounted) return;
        final reviewed = await _review(incoming);
        if (!mounted || reviewed == null) break;
        confirmed = true;
        if (replace) {
          _pages[firstIndex] = reviewed;
          break;
        }
        _pages.add(reviewed);
        widget.session.draft?.schedule(_pages);
      }
      if (mounted && confirmed) _select(firstIndex);
      final warning = importFailureMessage(result);
      if (mounted && warning != null) message(context, warning);
      final draft = widget.session.draft;
      if (mounted &&
          capture?.id != null &&
          result.failures == 0 &&
          (!confirmed || draft != null)) {
        await draft?.flush();
        await capture!.discard();
      }
    } catch (error) {
      if (mounted) {
        message(
          context,
          'Could not open the image source. ${errorText(error)}',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _select(int index, {bool refresh = true}) {
    setState(() {
      _index = index;
      if (refresh) {
        _previews.cancelPending();
        _preview = _pages.isEmpty ? null : _renderPreview(_pages[index]);
        _updateFilterPreviews(_pages.isEmpty ? null : _pages[index]);
      }
    });
    widget.session.draft?.schedule(_pages);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealSelectedPage());
  }

  void _updateFilterPreviews(ScanPage? page) {
    final key = page == null
        ? null
        : documentPreviewKey(page, thumbnails: true);
    if (_thumbnails?.key == key) return;
    _thumbnails?.cancelPending();
    if (page == null || key == null) {
      _thumbnails = null;
      return;
    }
    final images = _filterCache.remove(key) ?? <DocFilter, Uint8List>{};
    _filterCache[key] = images;
    if (_filterCache.length > 8) {
      _filterCache.remove(_filterCache.keys.first);
    }
    _thumbnails = _FilterThumbnails(page, key, images);
  }

  Future<Uint8List?> _thumbnail(DocFilter filter) {
    final active = _thumbnails!;
    return active.futures.putIfAbsent(filter, () {
      final cached = active.images[filter];
      if (cached != null) return Future.value(cached);
      final result = active.pending[filter] = Completer<Uint8List?>();
      unawaited(_renderThumbnails());
      return result.future;
    });
  }

  Future<void> _renderThumbnails() async {
    if (_renderingThumbnails) return;
    _renderingThumbnails = true;
    try {
      while (mounted) {
        final active = _thumbnails;
        if (active == null || active.pending.isEmpty) break;
        final visible = _preview;
        try {
          await visible;
        } catch (_) {
          // The main preview reports its own error.
        }
        if (!mounted || active != _thumbnails || visible != _preview) continue;
        final batch = active.pending.entries.take(2).toList();
        for (final request in batch) {
          active.pending.remove(request.key);
        }
        try {
          final images = await _renderer.thumbnails(
            active.page,
            filters: batch.map((request) => request.key).toList(),
          );
          active.images.addAll(images);
          for (final request in batch) {
            request.value.complete(images[request.key]);
          }
        } catch (error) {
          for (final request in batch) {
            request.value.complete(null);
          }
          if (mounted) debugPrint('Filter thumbnails: $error');
        }
      }
    } finally {
      _renderingThumbnails = false;
    }
  }

  Future<Uint8List?> _renderPreview(ScanPage page) async {
    final key = documentPreviewKey(page);
    final saved = _cachedPreviews.remove(key);
    if (saved != null) {
      _cachedPreviews[key] = saved;
      return saved;
    }
    final preview = await _previews.submit(() => _renderer.render(page));
    if (preview != null && mounted) {
      _cachedPreviews[key] = preview;
      if (_cachedPreviews.length > 12) {
        _cachedPreviews.remove(_cachedPreviews.keys.first);
      }
    }
    return preview;
  }

  Future<void> _pickSource() async {
    final useCamera = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Capture page'),
              onTap: () => Navigator.pop(context, true),
            ),
            ListTile(
              leading: const Icon(Icons.collections_outlined),
              title: const Text('Import from gallery'),
              onTap: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    );
    if (useCamera != null && mounted) {
      await _acquire(camera: useCamera);
    }
  }

  Future<void> _crop(ScanPage page) async {
    final crop = await context.push<ScanPage>('/crop', extra: page);
    if (!mounted || crop == null) return;
    _pages[_index] = crop;
    _select(_index);
  }

  Future<void> _erase(ScanPage page) async {
    final updated = await Navigator.of(context).push<ScanPage>(
      MaterialPageRoute(builder: (_) => SmartEraserScreen(page: page)),
    );
    if (!mounted || updated == null) return;
    final index = _pages.indexWhere((item) => item.source == page.source);
    if (index == -1) return;
    _pages[index] = updated;
    _select(index);
  }

  void _chooseFilter(DocFilter filter, {bool all = false}) {
    if (all) {
      for (var i = 0; i < _pages.length; i++) {
        _pages[i] = _pages[i].edit(filter: filter);
      }
    } else {
      if (_pages[_index].filter == filter) return;
      _pages[_index] = _pages[_index].edit(filter: filter);
    }
    _select(_index);
  }

  void _remove() {
    _pages.removeAt(_index);
    _select(_index.clamp(0, _pages.isEmpty ? 0 : _pages.length - 1));
  }

  @override
  void dispose() {
    _previews.cancelPending();
    _thumbnails?.cancelPending();
    _worker?.close();
    _pageScroll.dispose();
    _draftLifecycle?.dispose();
    unawaited(
      (widget.session.draft?.flush().catchError(printDraftError) ??
              Future<void>.value())
          .whenComplete(widget.session.workspace.dispose)
          .catchError((Object error) => debugPrint('Session cleanup: $error')),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = _pages.isEmpty ? null : _pages[_index];
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Edit document'),
          actions: [
            if (page != null)
              IconButton(
                tooltip: 'Extract text',
                icon: const Icon(Icons.text_fields),
                onPressed: _busy
                    ? null
                    : () => context.push(
                        '/ocr',
                        extra: List<ScanPage>.of(_pages),
                      ),
              ),
            if (page != null)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text('Page ${_index + 1} of ${_pages.length}'),
              ),
          ],
        ),
        bottomNavigationBar: page == null
            ? null
            : SafeArea(
                minimum: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Align(
                  heightFactor: 1,
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => context.push(
                            '/pdf',
                            extra: PdfExportRequest(
                              List<ScanPage>.of(_pages),
                              widget.session.draft,
                            ),
                          ),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Export PDF'),
                  ),
                ),
              ),
        body: ContentWidth(
          child: _busy
              ? const Center(
                  child: CircularProgressIndicator(
                    semanticsLabel: 'Preparing images',
                  ),
                )
              : page == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Notice(
                        Icons.note_add_outlined,
                        'No pages yet',
                        'Capture a page or select images to start a document.',
                      ),
                      FilledButton.icon(
                        onPressed: _pickSource,
                        icon: const Icon(Icons.add),
                        label: const Text('Add pages'),
                      ),
                    ],
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) => ListView(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                    children: [
                      SizedBox(
                        height: (constraints.maxHeight - 208).clamp(
                          150.0,
                          680.0,
                        ),
                        child: _documentPanel(page),
                      ),
                      const SizedBox(height: 6),
                      _filterCarousel(page),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton.icon(
                            onPressed: _pickSource,
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Add pages'),
                          ),
                          PopupMenuButton<_PageAction>(
                            tooltip: 'More page actions',
                            onSelected: (action) => switch (action) {
                              _PageAction.erase => unawaited(_erase(page)),
                              _PageAction.delete => _remove(),
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: _PageAction.erase,
                                child: Text('Smart Eraser'),
                              ),
                              PopupMenuItem(
                                value: _PageAction.delete,
                                child: Text('Delete page'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      SizedBox(height: 66, child: _pageStrip()),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _documentPanel(ScanPage page) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            bottom: 44,
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                children: [
                  for (final child in previous)
                    IgnorePointer(child: ExcludeSemantics(child: child)),
                  ?current,
                ],
              ),
              child: FutureBuilder<Uint8List?>(
                key: ValueKey(page.source),
                future: _preview,
                builder: (context, snapshot) => Stack(
                  fit: StackFit.expand,
                  children: [
                    DocumentViewport(
                      onStep: (delta) => _step(delta, page.source),
                      child: snapshot.hasError
                          ? Center(child: Text(errorText(snapshot.error!)))
                          : snapshot.hasData
                          ? Image.memory(
                              snapshot.data!,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                              semanticLabel: 'Processed page ${_index + 1}',
                            )
                          : const SizedBox.expand(),
                    ),
                    Align(
                      alignment: Alignment.center,
                      child: IgnorePointer(
                        child: PreviewWaveform(
                          waiting:
                              snapshot.connectionState ==
                              ConnectionState.waiting,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 2,
            bottom: 0,
            child: IconButton(
              tooltip: 'Crop',
              icon: const Icon(Icons.crop),
              onPressed: () => _crop(page),
            ),
          ),
          Positioned(
            right: 2,
            bottom: 0,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Retake page',
                  icon: const Icon(Icons.camera_alt_outlined),
                  onPressed: () => _acquire(camera: true, replace: true),
                ),
                IconButton(
                  tooltip: 'Replace page',
                  icon: const Icon(Icons.collections_outlined),
                  onPressed: () => _acquire(camera: false, replace: true),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterCarousel(ScanPage page) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 78,
            child: ListView.separated(
              key: const PageStorageKey('document filters'),
              scrollDirection: Axis.horizontal,
              cacheExtent: 110,
              itemCount: DocFilter.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final filter = DocFilter.values[index];
                final selected = page.filter == filter;
                return SizedBox(
                  width: 79,
                  child: Semantics(
                    selected: selected,
                    child: OutlinedButton(
                      onPressed: () => _chooseFilter(filter),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.all(4),
                        side: BorderSide(
                          width: selected ? 2 : 1,
                          color: selected
                              ? colors.primary
                              : colors.outlineVariant,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            flex: 4,
                            child: SizedBox(
                              height: 39,
                              child: FutureBuilder<Uint8List?>(
                                key: ValueKey(_thumbnails!.key),
                                future: _thumbnail(filter),
                                builder: (context, snapshot) => snapshot.hasData
                                    ? Image.memory(
                                        snapshot.data!,
                                        fit: BoxFit.contain,
                                        excludeFromSemantics: true,
                                      )
                                    : const Icon(
                                        Icons.filter_b_and_w,
                                        size: 17,
                                      ),
                              ),
                            ),
                          ),
                          Flexible(
                            flex: 3,
                            child: Text(
                              filter.label,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        if (_pages.length > 1)
          IconButton(
            tooltip: 'Apply selected filter to all pages',
            icon: const Icon(Icons.layers_outlined),
            onPressed: () {
              _chooseFilter(page.filter, all: true);
              message(context, 'Filter applied to all pages');
            },
          ),
      ],
    );
  }

  Widget _pageStrip() => ReorderableListView.builder(
    scrollController: _pageScroll,
    itemExtent: _pageTileWidth,
    scrollDirection: Axis.horizontal,
    buildDefaultDragHandles: false,
    itemCount: _pages.length,
    onReorder: (oldIndex, newIndex) {
      final selected = _pages[_index];
      final item = _pages.removeAt(oldIndex);
      _pages.insert(newIndex > oldIndex ? newIndex - 1 : newIndex, item);
      _select(_pages.indexOf(selected), refresh: false);
    },
    itemBuilder: (context, index) {
      final item = _pages[index];
      final colors = Theme.of(context).colorScheme;
      return ReorderableDelayedDragStartListener(
        key: ValueKey(item.source),
        index: index,
        child: Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Semantics(
            selected: _index == index,
            label: 'Page ${index + 1}. Hold and drag to reorder.',
            child: InkWell(
              onTap: () {
                if (index != _index) _select(index);
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: _pageTileWidth - 6,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _index == index
                        ? colors.primary
                        : colors.outlineVariant,
                  ),
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: RotatedBox(
                        quarterTurns: item.turns,
                        child: Image.file(
                          File(item.thumbnail),
                          fit: BoxFit.contain,
                          cacheWidth: 130,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                    Text(
                      '${index + 1}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
