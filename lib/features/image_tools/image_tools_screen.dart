import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/image_processing.dart';
import '../../core/media_files.dart';
import '../../core/platform_files.dart';
import '../../core/ui.dart';
import '../../core/workspace.dart';
import 'image_tools_service.dart';

class ImageToolsScreen extends StatefulWidget {
  const ImageToolsScreen({super.key});

  @override
  State<ImageToolsScreen> createState() => _ImageToolsState();
}

class _ImageToolsState extends State<ImageToolsScreen> {
  final _width = TextEditingController(text: '1920');
  final _height = TextEditingController(text: '1080');
  final _percent = TextEditingController(text: '50');
  var _images = <XFile>[];
  var _results = <UtilityResult>[];
  var _tool = ImageTool.compress;
  var _format = UtilityFormat.jpeg;
  var _renderedFormat = UtilityFormat.jpeg;
  var _quality = 80;
  var _byPercent = false;
  var _locked = true;
  var _before = false;
  var _selected = 0;
  var _page = 0;
  var _running = false;
  var _picking = false;
  var _exporting = false;
  var _cancelled = false;
  String? _error;
  Workspace? _workspace;
  Future<void>? _task;

  bool get _busy => _running || _picking || _exporting;

  Future<void> _pick() async {
    setState(() => _picking = true);
    try {
      final images = await gallery.pickMultiImage();
      if (!mounted) {
        await _release(images);
        return;
      }
      if (images.isEmpty) return;
      final previous = _images;
      final workspace = _workspace;
      setState(() {
        _images = images;
        _results = [];
        _workspace = null;
        _error = null;
      });
      await workspace?.dispose();
      await _release(previous);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  ImageResize? _resize() {
    if (_tool != ImageTool.resize) return null;
    final percent = _byPercent ? int.tryParse(_percent.text) : null;
    if (_byPercent && percent == null) {
      throw const FormatException('Enter a resize percentage.');
    }
    return (
      width: int.tryParse(_width.text),
      height: int.tryParse(_height.text),
      percent: percent,
      locked: _locked,
    );
  }

  Future<void> _process() async {
    setState(() {
      _running = true;
      _cancelled = false;
      _error = null;
      _page = 0;
    });
    final format = _format;
    Workspace? pending;
    try {
      final resize = _resize();
      pending = await Workspace.create();
      final batch = await processImages(
        _images,
        pending,
        tool: _tool,
        format: format,
        quality: _quality,
        resize: resize,
        cancelled: () => !mounted || _cancelled,
        onPage: (page) => setState(() => _page = page),
      );
      if (!mounted || _cancelled) return;
      if (batch.failed > 0) {
        setState(
          () => _error =
              '${batch.failed} of ${_images.length} images failed. ${errorText(batch.lastError!)}',
        );
      }
      if (batch.results.isEmpty) return;
      final previous = _workspace;
      setState(() {
        _workspace = pending;
        _results = batch.results;
        _renderedFormat = format;
        _selected = 0;
        _before = false;
      });
      pending = null;
      await previous?.dispose();
    } on ImageWorkCancelled {
      if (mounted) setState(() => _error = 'Processing cancelled.');
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      await pending?.dispose();
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _export({required bool share}) async {
    final result = _results[_selected];
    setState(() => _exporting = true);
    try {
      if (share) {
        await SharePlus.instance.share(
          ShareParams(
            files: [
              for (final output in _results)
                XFile(output.path, mimeType: _renderedFormat.mime),
            ],
            fileNameOverrides: [for (final output in _results) output.name],
          ),
        );
      } else if (await saveCopy(
        result.path,
        result.name,
        _renderedFormat.mime,
      )) {
        if (mounted) message(context, 'Image saved.');
      }
    } catch (error) {
      if (mounted) message(context, errorText(error));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _release(List<XFile> images) async {
    for (final image in images) {
      await removePickerCache(image);
    }
  }

  @override
  void dispose() {
    _cancelled = true;
    final workspace = _workspace;
    final images = _images;
    unawaited(
      (_task ?? Future<void>.value()).whenComplete(() async {
        await workspace?.dispose();
        await _release(images);
      }),
    );
    for (final controller in [_width, _height, _percent]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = _results.isEmpty ? null : _results[_selected];
    return Scaffold(
      appBar: AppBar(title: const Text('Image Tools')),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _images.isEmpty
                        ? 'Choose images'
                        : '${_images.length} selected',
                  ),
                ),
                IconButton(
                  tooltip: 'Choose images',
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  onPressed: _busy ? null : _pick,
                ),
              ],
            ),
            _choice<ImageTool>(
              'Tool',
              _tool,
              ImageTool.values,
              (item) => item.label,
              (value) => _tool = value,
            ),
            _choice<UtilityFormat>(
              'Output format',
              _format,
              UtilityFormat.values,
              (item) => item.label,
              (value) => _format = value,
            ),
            if (_format == UtilityFormat.jpeg)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('JPEG fills transparent areas with white.'),
              ),
            if (_tool == ImageTool.metadata)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'The new file omits location and other photo metadata.',
                ),
              ),
            if (_tool == ImageTool.resize) ..._resizeControls(),
            if (_tool == ImageTool.compress &&
                _format != UtilityFormat.png) ...[
              Text('Quality · $_quality%'),
              Slider(
                value: _quality.toDouble(),
                min: 10,
                max: 100,
                divisions: 90,
                label: '$_quality%',
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _quality = value.round()),
              ),
            ],
            if (_running) ...[
              Text(
                _cancelled
                    ? 'Cancelling…'
                    : 'Processing image $_page of ${_images.length}',
              ),
              LinearProgressIndicator(
                value: _images.isEmpty
                    ? null
                    : (_page - 1).clamp(0, _images.length) / _images.length,
              ),
              TextButton(
                onPressed: _cancelled
                    ? null
                    : () => setState(() => _cancelled = true),
                child: const Text('Cancel processing'),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton(
                  onPressed: _busy || _images.isEmpty
                      ? null
                      : () => _task = _process(),
                  child: const Text('Process images'),
                ),
              ),
            if (_error case final error?)
              Semantics(liveRegion: true, child: Text(error)),
            if (result != null) ...[
              const SizedBox(height: 12),
              _choice<int>(
                'Result',
                _selected,
                List.generate(_results.length, (i) => i),
                (i) => _results[i].name,
                (i) => _selected = i,
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${result.width} × ${result.height} · ${displaySize(result.before)} → ${displaySize(result.after)}',
                    ),
                  ),
                  IconButton(
                    tooltip: _before
                        ? 'Show processed image'
                        : 'Show original image',
                    isSelected: _before,
                    icon: const Icon(Icons.compare_outlined),
                    onPressed: () => setState(() => _before = !_before),
                  ),
                ],
              ),
              SizedBox(
                height: 230,
                child: Image.file(
                  File(_before ? result.source : result.path),
                  fit: BoxFit.contain,
                  cacheWidth: 720,
                  semanticLabel: _before ? 'Original image' : 'Processed image',
                  errorBuilder: (_, _, _) =>
                      const Center(child: Text('Preview unavailable.')),
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Share results',
                    icon: const Icon(Icons.share_outlined),
                    onPressed: _busy
                        ? null
                        : () => _task = _export(share: true),
                  ),
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _task = _export(share: false),
                    icon: const Icon(Icons.save_alt),
                    label: const Text('Save image'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _choice<T>(
    String label,
    T value,
    List<T> entries,
    String Function(T) name,
    ValueChanged<T> change,
  ) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          value: value,
          items: [
            for (final entry in entries)
              DropdownMenuItem(
                value: entry,
                child: Text(
                  name(entry),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: _busy
              ? null
              : (value) {
                  if (value != null) setState(() => change(value));
                },
        ),
      ),
    ),
  );

  List<Widget> _resizeControls() => [
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Resize by percentage'),
      value: _byPercent,
      onChanged: _busy ? null : (value) => setState(() => _byPercent = value),
    ),
    if (_byPercent)
      _number(_percent, 'Percent')
    else ...[
      Row(
        children: [
          Expanded(child: _number(_width, 'Width')),
          const SizedBox(width: 8),
          Expanded(child: _number(_height, 'Height')),
        ],
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Lock aspect ratio'),
        value: _locked,
        onChanged: _busy ? null : (value) => setState(() => _locked = value),
      ),
      Wrap(
        spacing: 8,
        children: [
          for (final (w, h) in [(1920, 1080), (1280, 720), (640, 480)])
            ActionChip(
              label: Text('$w × $h'),
              onPressed: _busy
                  ? null
                  : () {
                      _width.text = '$w';
                      _height.text = '$h';
                    },
            ),
        ],
      ),
    ],
  ];

  Widget _number(TextEditingController controller, String label) => TextField(
    controller: controller,
    enabled: !_busy,
    keyboardType: TextInputType.number,
    decoration: InputDecoration(labelText: label),
  );
}
