import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../core/platform_files.dart';
import '../../core/sharing.dart';
import '../../core/ui.dart';
import '../../core/workspace.dart';
import '../pdf_export/pdf_viewer.dart';
import 'library_store.dart';

enum FileAction { share, saveCopy, print, rename, delete }

class FileScreen extends ConsumerStatefulWidget {
  const FileScreen({required this.item, this.initialAction, super.key});
  final LibraryItem item;
  final FileAction? initialAction;

  @override
  ConsumerState<FileScreen> createState() => _FileScreenState();
}

class _FileScreenState extends ConsumerState<FileScreen> {
  late var _item = widget.item;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    final action = widget.initialAction;
    if (action != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_apply(action));
      });
    }
  }

  String get _mime => switch (_item.extension) {
    'pdf' => 'application/pdf',
    'png' => 'image/png',
    _ => 'image/jpeg',
  };

  Future<String?> _rename() {
    var name = _item.name;
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename file'),
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Filename'),
          onChanged: (value) => name = value,
          onFieldSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, name),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _confirmDelete() => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete file?'),
      content: Text('${_item.name} will be removed from Documents.'),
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

  Future<void> _apply(FileAction action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final library = ref.read(libraryProvider.notifier);
      switch (action) {
        case FileAction.share:
          await shareLocalFile(context, _item.file, _item.name, _mime);
        case FileAction.saveCopy:
          final saved = await saveCopy(_item.file.path, _item.name, _mime);
          if (saved && mounted) message(context, 'Copy saved');
        case FileAction.print:
          await Printing.layoutPdf(
            name: _item.name,
            dynamicLayout: false,
            onLayout: (_) => _item.file.readAsBytes(),
          );
        case FileAction.rename:
          final name = await _rename();
          if (name == null || !mounted) return;
          final renamed = await library.rename(_item, name);
          if (mounted) setState(() => _item = renamed);
        case FileAction.delete:
          if (await _confirmDelete() != true || !mounted) return;
          await library.delete(_item);
          if (mounted) {
            message(context, 'File deleted');
            context.pop();
          }
      }
    } catch (error) {
      if (mounted) message(context, errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(
      context,
    ).formatFullDate(_item.created);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              onPressed: _busy ? null : () => _apply(FileAction.share),
              icon: const Icon(Icons.share_outlined),
              tooltip: 'Share',
            ),
            PopupMenuButton<FileAction>(
              enabled: !_busy,
              tooltip: 'File actions',
              onSelected: _apply,
              itemBuilder: (_) => [
                if (Platform.isAndroid)
                  const PopupMenuItem(
                    value: FileAction.saveCopy,
                    child: Text('Save a copy'),
                  ),
                if (_item.isPdf)
                  const PopupMenuItem(
                    value: FileAction.print,
                    child: Text('Print'),
                  ),
                const PopupMenuItem(
                  value: FileAction.rename,
                  child: Text('Rename'),
                ),
                const PopupMenuItem(
                  value: FileAction.delete,
                  child: Text('Delete'),
                ),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (_busy) const LinearProgressIndicator(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Text(
                  '$date · ${displaySize(_item.bytes)}',
                  textAlign: TextAlign.center,
                ),
              ),
              Expanded(
                child: _item.isPdf
                    ? PdfViewer(file: _item.file, pages: _item.pages ?? 1)
                    : InteractiveViewer(
                        maxScale: 8,
                        child: Center(
                          child: Image.file(
                            _item.file,
                            cacheWidth: 2000,
                            fit: BoxFit.contain,
                            semanticLabel: _item.name,
                            errorBuilder: (_, error, _) => Notice(
                              Icons.broken_image_outlined,
                              'Preview unavailable',
                              errorText(error),
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
