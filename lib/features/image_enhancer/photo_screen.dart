import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/image_processing.dart';
import '../../core/latest_preview.dart';
import '../../core/design.dart';
import '../../core/media_files.dart';
import '../../core/models.dart';
import '../../core/ui.dart';
import '../../core/workspace.dart';
import '../document_library/library_store.dart';
import '../settings/preferences.dart';

class PhotoScreen extends ConsumerStatefulWidget {
  const PhotoScreen({super.key});

  @override
  ConsumerState<PhotoScreen> createState() => _PhotoScreenState();
}

class _PhotoScreenState extends ConsumerState<PhotoScreen> {
  final _values = <Adjustment, double>{};
  var _automatic = false;
  var _original = false;
  var _busy = false;
  ImportedImage? _image;
  Future<Workspace>? _workspace;
  Future<Uint8List?>? _preview;
  final _previews = LatestPreview<Uint8List>();
  Timer? _debounce;
  var _adjustment = Adjustment.brightness;
  var _holding = false;
  final _undo = <PhotoEdits>[];
  final _redo = <PhotoEdits>[];

  PhotoEdits get _edits => (values: Map.of(_values), automatic: _automatic);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_pick());
    });
  }

  Future<void> _pick() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await gallery.pickImage(source: ImageSource.gallery);
      if (!mounted || file == null) return;
      final image = await copyImage(
        file,
        await (_workspace ??= Workspace.create()),
      );
      if (mounted) {
        _debounce?.cancel();
        _previews.cancelPending();
        setState(() {
          _image = image;
          _values.clear();
          _undo.clear();
          _redo.clear();
          _automatic = _original = false;
          _preview = null;
        });
      }
    } catch (error) {
      if (mounted) {
        message(context, 'Could not open the photo. ${errorText(error)}');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _remember() {
    _undo.add(_edits);
    if (_undo.length > 30) _undo.removeAt(0);
    _redo.clear();
  }

  void _restore(List<PhotoEdits> from, List<PhotoEdits> to) {
    if (from.isEmpty) return;
    to.add(_edits);
    final edit = from.removeLast();
    setState(() {
      _values
        ..clear()
        ..addAll(edit.values);
      _automatic = edit.automatic;
    });
    _schedulePreview();
  }

  void _schedulePreview() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      final thumbnail = _image!.thumbnail;
      final edits = _edits;
      _previews.cancelPending();
      setState(
        () => _preview =
            !_automatic && _values.values.every((value) => value == 0)
            ? null
            : _previews.submit(() => photoPreview(thumbnail, edits)),
      );
    });
  }

  Future<({String name, PhotoFormat format})?> _askExport() async {
    final defaults = await ref.read(preferencesProvider.future);
    if (!mounted) return null;
    var name = 'Enhanced photo';
    var format = defaults.format;
    return showDialog<({String name, PhotoFormat format})>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Export photo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: name,
                onChanged: (value) => name = value,
                decoration: const InputDecoration(labelText: 'Filename'),
              ),
              const SizedBox(height: 16),
              OptionBar(
                values: PhotoFormat.values,
                selected: format,
                label: (value) => value.label,
                onChanged: (value) => refresh(() => format = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, (name: name, format: format)),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_busy) return;
    File? output;
    try {
      final options = await _askExport();
      if (!mounted || options == null) return;
      setState(() => _busy = true);
      final workspace = await _workspace!;
      final format = options.format;
      output = File(workspace.nextPath(format.name));
      await exportPhoto(_image!.source, output.path, _edits, format);
      if (!mounted) return;
      final saved = await ref
          .read(libraryProvider.notifier)
          .save(output, options.name, format.name);
      if (mounted) {
        message(context, '${saved.name} saved to Documents');
        unawaited(context.push<void>('/file', extra: saved));
      }
    } catch (error) {
      if (mounted) {
        message(context, 'Could not save the photo. ${errorText(error)}');
      }
    } finally {
      if (output != null) {
        try {
          if (await output.exists()) await output.delete();
        } catch (error) {
          debugPrint('Photo cache cleanup: $error');
        }
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _previews.cancelPending();
    final workspace = _workspace;
    if (workspace != null) {
      unawaited(
        workspace
            .then((value) => value.dispose())
            .catchError((Object error) => debugPrint('Photo cleanup: $error')),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Enhance photo'),
          actions: [
            if (image != null)
              IconButton(
                onPressed: _busy ? null : _pick,
                tooltip: 'Choose another photo',
                icon: const Icon(Icons.photo_library_outlined),
              ),
            TextButton(
              onPressed: image == null || _busy ? null : _save,
              child: const Text('Export'),
            ),
          ],
        ),
        body: ContentWidth(
          child: _busy
              ? const Center(child: CircularProgressIndicator())
              : image == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Notice(
                        Icons.image_outlined,
                        'Choose a photo',
                        'Open a photo from your device to adjust it.',
                      ),
                      FilledButton.icon(
                        onPressed: _pick,
                        icon: const Icon(Icons.collections_outlined),
                        label: const Text('Open gallery'),
                      ),
                    ],
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final colors = Theme.of(context).colorScheme;
                    final value = _values[_adjustment] ?? 0;
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                      children: [
                        SizedBox(
                          height: (constraints.maxHeight * .58).clamp(160, 600),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              ScanDesign.radius,
                            ),
                            child: ColoredBox(
                              color: colors.surfaceContainerLow,
                              child: GestureDetector(
                                onLongPressStart: (_) =>
                                    setState(() => _holding = true),
                                onLongPressEnd: (_) =>
                                    setState(() => _holding = false),
                                onLongPressCancel: () =>
                                    setState(() => _holding = false),
                                child: FutureBuilder<Uint8List?>(
                                  future: _preview,
                                  builder: (context, snapshot) {
                                    final before =
                                        _holding ||
                                        _original ||
                                        _preview == null ||
                                        snapshot.data == null;
                                    return Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        InteractiveViewer(
                                          child: Center(
                                            child: before
                                                ? Image.file(
                                                    File(image.thumbnail),
                                                    fit: BoxFit.contain,
                                                    semanticLabel:
                                                        'Original photo',
                                                  )
                                                : Image.memory(
                                                    snapshot.data!,
                                                    fit: BoxFit.contain,
                                                    gaplessPlayback: true,
                                                    semanticLabel:
                                                        'Enhanced photo',
                                                  ),
                                          ),
                                        ),
                                        if (snapshot.hasError)
                                          Align(
                                            alignment: Alignment.bottomCenter,
                                            child: Material(
                                              child: Padding(
                                                padding: const EdgeInsets.all(
                                                  8,
                                                ),
                                                child: Text(
                                                  errorText(snapshot.error!),
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (!before &&
                                            snapshot.connectionState ==
                                                ConnectionState.waiting)
                                          const Align(
                                            alignment: Alignment.bottomCenter,
                                            child: LinearProgressIndicator(),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OptionBar(
                                values: const [true, false],
                                selected: _original,
                                label: (value) => value ? 'Before' : 'After',
                                onChanged: (value) =>
                                    setState(() => _original = value),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: 'Undo photo adjustment',
                              onPressed: _undo.isEmpty
                                  ? null
                                  : () => _restore(_undo, _redo),
                              icon: const Icon(Icons.undo),
                            ),
                            IconButton(
                              tooltip: 'Redo photo adjustment',
                              onPressed: _redo.isEmpty
                                  ? null
                                  : () => _restore(_redo, _undo),
                              icon: const Icon(Icons.redo),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 48,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemCount: Adjustment.values.length,
                            itemBuilder: (context, index) {
                              final adjustment = Adjustment.values[index];
                              return ChoiceChip(
                                label: Text(adjustment.label),
                                selected: adjustment == _adjustment,
                                onSelected: (_) =>
                                    setState(() => _adjustment = adjustment),
                              );
                            },
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${_adjustment.label} · ${(value * 100).round()}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            IconButton(
                              tooltip:
                                  'Reset ${_adjustment.label.toLowerCase()}',
                              onPressed: value == 0
                                  ? null
                                  : () {
                                      _remember();
                                      setState(
                                        () => _values.remove(_adjustment),
                                      );
                                      _schedulePreview();
                                    },
                              icon: const Icon(Icons.restart_alt),
                            ),
                          ],
                        ),
                        Slider(
                          value: value,
                          min: _adjustment.positiveOnly ? 0 : -1,
                          semanticFormatterCallback: (value) =>
                              '${_adjustment.label} ${(value * 100).round()}',
                          onChangeStart: (_) => _remember(),
                          onChanged: (value) {
                            setState(() => _values[_adjustment] = value);
                            _schedulePreview();
                          },
                        ),
                        const Divider(),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Automatic enhancement'),
                          value: _automatic,
                          onChanged: (value) {
                            _remember();
                            setState(() => _automatic = value);
                            _schedulePreview();
                          },
                        ),
                        TextButton(
                          onPressed:
                              !_automatic &&
                                  _values.values.every((value) => value == 0)
                              ? null
                              : () {
                                  _remember();
                                  setState(() {
                                    _values.clear();
                                    _automatic = false;
                                  });
                                  _schedulePreview();
                                },
                          child: const Text('Reset all adjustments'),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }
}
