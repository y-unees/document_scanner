import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/ui.dart';
import '../../core/design.dart';
import '../../core/platform_files.dart';
import '../../core/workspace.dart';
import 'library_store.dart';

enum _Sort {
  date('Newest first'),
  name('Name'),
  size('Largest first');

  const _Sort(this.label);
  final String label;
}

final _pdfThumbnail = FutureProvider.autoDispose.family<Uint8List, String>(
  (ref, path) => renderPdfPage(path, 0, maxEdge: 240),
);

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  String _query = '';
  _Sort _sort = _Sort.date;
  var _grid = false;
  var _deleting = false;
  final _selected = <String>{};

  Future<void> _chooseSort() async {
    final sort = await showModalBottomSheet<_Sort>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in _Sort.values)
              ListTile(
                title: Text(option.label),
                selected: option == _sort,
                trailing: option == _sort ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, option),
              ),
          ],
        ),
      ),
    );
    if (sort != null && mounted) setState(() => _sort = sort);
  }

  void _toggle(LibraryItem item) => setState(() {
    if (!_selected.remove(item.file.path)) _selected.add(item.file.path);
  });

  Future<void> _deleteSelected(List<LibraryItem> items) async {
    if (_deleting) return;
    final targets = items
        .where((item) => _selected.contains(item.file.path))
        .toList();
    if (targets.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Delete ${targets.length} ${targets.length == 1 ? 'file' : 'files'}?',
        ),
        content: const Text(
          'The selected items will be removed from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _deleting = true);
    final controller = ref.read(libraryProvider.notifier);
    try {
      for (final item in targets) {
        await controller.delete(item);
        _selected.remove(item.file.path);
      }
    } catch (error) {
      if (mounted) message(context, errorText(error));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    return PopScope(
      canPop: _selected.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_deleting && _selected.isNotEmpty) {
          setState(_selected.clear);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _selected.isEmpty ? 'Documents' : '${_selected.length} selected',
          ),
          actions: [
            if (_selected.isEmpty) ...[
              IconButton(
                tooltip: _grid ? 'List view' : 'Grid view',
                onPressed: () => setState(() => _grid = !_grid),
                icon: Icon(
                  _grid ? Icons.view_list_outlined : Icons.grid_view_outlined,
                ),
              ),
              IconButton(
                tooltip: 'Sort documents',
                onPressed: _chooseSort,
                icon: const Icon(Icons.sort),
              ),
            ] else ...[
              IconButton(
                tooltip: 'Clear selection',
                onPressed: _deleting ? null : () => setState(_selected.clear),
                icon: const Icon(Icons.close),
              ),
              IconButton(
                tooltip: 'Delete selected files',
                onPressed: _deleting
                    ? null
                    : () => _deleteSelected(library.value ?? []),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ],
        ),
        body: ContentWidth(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search by filename',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
              ),
              Expanded(
                child: library.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (error, _) => Center(child: Text(errorText(error))),
                  data: (items) {
                    final filtered =
                        items
                            .where(
                              (item) =>
                                  item.name.toLowerCase().contains(_query),
                            )
                            .toList()
                          ..sort(
                            (a, b) => switch (_sort) {
                              _Sort.date => b.created.compareTo(a.created),
                              _Sort.name => a.name.toLowerCase().compareTo(
                                b.name.toLowerCase(),
                              ),
                              _Sort.size => b.bytes.compareTo(a.bytes),
                            },
                          );
                    if (filtered.isEmpty) {
                      return Center(
                        child: _query.isEmpty
                            ? const Notice(
                                Icons.folder_open,
                                'Your library is empty',
                                'Saved PDFs and photos will appear here.',
                              )
                            : const Notice(
                                Icons.search_off,
                                'No matching files',
                                'Try searching for a different filename.',
                              ),
                      );
                    }
                    Widget itemAt(int index) {
                      final item = filtered[index];
                      return LibraryTile(
                        key: ValueKey(item.file.path),
                        item: item,
                        grid: _grid,
                        selected: _selected.contains(item.file.path),
                        select: _deleting ? null : () => _toggle(item),
                        onOpen: _deleting || _selected.isNotEmpty
                            ? () {
                                if (!_deleting) _toggle(item);
                              }
                            : null,
                      );
                    }

                    return _grid
                        ? GridView.builder(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                            itemCount: filtered.length,
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 205,
                                  mainAxisExtent: 208,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 10,
                                ),
                            itemBuilder: (_, index) => itemAt(index),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                            itemCount: filtered.length,
                            itemBuilder: (_, index) => itemAt(index),
                          );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LibraryTile extends StatelessWidget {
  const LibraryTile({
    required this.item,
    this.grid = false,
    this.selected = false,
    this.select,
    this.onOpen,
    super.key,
  });
  final LibraryItem item;
  final bool grid;
  final bool selected;
  final VoidCallback? select;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(
      context,
    ).formatMediumDate(item.created);
    final pages = item.pages == null
        ? ''
        : ' · ${item.pages} page${item.pages == 1 ? '' : 's'}';
    final open = onOpen ?? () => context.push('/file', extra: item);
    final colors = Theme.of(context).colorScheme;
    final metadata = '$date · ${displaySize(item.bytes)}$pages';
    final menu = PopupMenuButton<String>(
      tooltip: 'File actions',
      onSelected: (action) => context.push('/file?action=$action', extra: item),
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'share', child: Text('Share')),
        const PopupMenuItem(value: 'rename', child: Text('Rename')),
        if (Platform.isAndroid)
          const PopupMenuItem(value: 'saveCopy', child: Text('Save a copy')),
        const PopupMenuItem(value: 'delete', child: Text('Delete')),
      ],
    );
    if (grid) {
      return Material(
        color: selected
            ? colors.surfaceContainerHighest
            : colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ScanDesign.radius),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: open,
          onLongPress: select,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SizedBox(
                        width: double.infinity,
                        child: _LibraryThumbnail(item),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      metadata,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: selected
                    ? IconButton(
                        tooltip: 'Deselect file',
                        onPressed: select,
                        icon: const Icon(Icons.check_circle),
                      )
                    : Material(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(ScanDesign.radius),
                        child: menu,
                      ),
              ),
            ],
          ),
        ),
      );
    }
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      selected: selected,
      selectedTileColor: colors.surfaceContainerHighest,
      leading: SizedBox(width: 42, height: 49, child: _LibraryThumbnail(item)),
      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(metadata),
      trailing: selected ? const Icon(Icons.check_circle) : menu,
      onTap: open,
      onLongPress: select,
    );
  }
}

class _LibraryThumbnail extends ConsumerWidget {
  const _LibraryThumbnail(this.item);
  final LibraryItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final icon = Center(
      child: Icon(
        item.isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined,
      ),
    );
    final colors = Theme.of(context).colorScheme;
    final bytes = item.isPdf && Platform.isAndroid
        ? ref.watch(_pdfThumbnail(item.file.path)).value
        : null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: ColoredBox(
        color: colors.surfaceContainer,
        child: item.isPdf
            ? bytes == null
                  ? icon
                  : Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    )
            : Image.file(
                item.file,
                cacheWidth: 240,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => icon,
              ),
      ),
    );
  }
}
