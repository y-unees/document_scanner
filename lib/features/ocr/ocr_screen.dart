import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/media_files.dart';
import '../../core/models.dart';
import '../../core/platform_files.dart';
import '../../core/ui.dart';
import '../../core/workspace.dart';
import 'ocr_service.dart';

class OcrScreen extends ConsumerStatefulWidget {
  const OcrScreen({super.key, this.pages = const []});
  final List<ScanPage> pages;

  @override
  ConsumerState<OcrScreen> createState() => _OcrScreenState();
}

class _OcrScreenState extends ConsumerState<OcrScreen> {
  final _text = TextEditingController();
  var _files = <XFile>[];
  var _language = OcrLanguage.english;
  OcrJob? _job;
  Future<void>? _processing;
  bool _picking = false;
  bool _saving = false;
  bool _hasResult = false;
  int _page = 0;
  String? _error;

  bool get _fromEditor => widget.pages.isNotEmpty;
  int get _count => _fromEditor ? widget.pages.length : _files.length;
  bool get _busy => _picking || _job != null || _saving;

  Future<void> _pick() async {
    setState(() => _picking = true);
    try {
      final files = await gallery.pickMultiImage();
      if (!mounted) {
        await _releaseFiles(files);
        return;
      }
      if (files.isEmpty) return;
      final previous = _files;
      setState(() {
        _files = files;
        _hasResult = false;
        _error = null;
        _text.clear();
      });
      await _releaseFiles(previous);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not open images. ${errorText(error)}');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _start() {
    final job = OcrJob();
    setState(() {
      _job = job;
      _page = 1;
      _error = null;
    });
    _processing = _recognize(job);
  }

  Future<void> _recognize(OcrJob job) async {
    final service = ref.read(ocrServiceProvider);
    final inputs = <OcrInput>[
      if (_fromEditor)
        for (final page in widget.pages) (path: page.source, page: page)
      else
        for (final image in _files) (path: image.path, page: null),
    ];
    final results = <OcrPage>[];
    try {
      for (final (index, input) in inputs.indexed) {
        job.check();
        setState(() => _page = index + 1);
        results.add(await service.recognize(input, _language, job));
      }
      job.check();
      if (!mounted) return;
      setState(() {
        _text.text = combineOcrPages(results);
        _hasResult = true;
      });
    } on OcrCancelled {
      // The previous editable result remains available.
    } catch (error) {
      if (mounted && !job.cancelled) {
        setState(
          () => _error = 'Page $_page could not be read. ${errorText(error)}',
        );
      }
    } finally {
      if (mounted) setState(() => _job = null);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    Workspace? workspace;
    try {
      workspace = await Workspace.create();
      final file = File(workspace.nextPath('txt'));
      await file.writeAsString(_text.text, flush: true);
      if (!mounted) return;
      final saved = await saveCopy(
        file.path,
        'ScanFlow-text.txt',
        'text/plain',
      );
      if (mounted && saved) message(context, 'Text saved.');
    } catch (error) {
      if (mounted) message(context, errorText(error));
    } finally {
      await workspace?.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _text.text));
    if (mounted) message(context, 'Text copied.');
  }

  static Future<void> _releaseFiles(List<XFile> files) async {
    for (final file in files) {
      await removePickerCache(file);
    }
  }

  @override
  void dispose() {
    final job = _job;
    if (job != null) unawaited(job.cancel());
    final files = _files;
    unawaited(
      (_processing ?? Future<void>.value()).whenComplete(
        () => _releaseFiles(files),
      ),
    );
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final job = _job;
    final hasText = _text.text.trim().isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Extract text')),
      body: SafeArea(
        top: false,
        child: ContentWidth(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _count == 0
                          ? 'Choose images to recognize'
                          : '$_count ${_count == 1 ? 'page' : 'pages'}',
                    ),
                  ),
                  if (!_fromEditor)
                    IconButton(
                      tooltip: 'Choose images',
                      onPressed: _busy ? null : _pick,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                    ),
                ],
              ),
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Recognition language',
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<OcrLanguage>(
                    isExpanded: true,
                    value: _language,
                    items: [
                      for (final language in OcrLanguage.values)
                        DropdownMenuItem(
                          value: language,
                          child: Text(language.label),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _language = value);
                            }
                          },
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (job != null) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    job.cancelled
                        ? 'Cancelling…'
                        : 'Recognizing page $_page of $_count',
                  ),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: (_page - 1) / _count),
                TextButton(
                  onPressed: job.cancelled
                      ? null
                      : () => setState(() => unawaited(job.cancel())),
                  child: const Text('Cancel recognition'),
                ),
              ] else if (_hasResult)
                OutlinedButton(
                  onPressed: !_busy && _count > 0 ? _start : null,
                  child: const Text('Recognize again'),
                )
              else
                FilledButton(
                  onPressed: !_busy && _count > 0 ? _start : null,
                  child: const Text('Recognize text'),
                ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(liveRegion: true, child: Text(error)),
                ),
              if (_hasResult) ...[
                const SizedBox(height: 16),
                if (!hasText) const Text('No text found.'),
                TextField(
                  controller: _text,
                  minLines: 5,
                  maxLines: 14,
                  readOnly: _busy,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Recognized text',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Copy text',
                      onPressed: hasText && !_busy ? _copy : null,
                      icon: const Icon(Icons.copy_outlined),
                    ),
                    IconButton(
                      tooltip: 'Share text',
                      onPressed: hasText && !_busy
                          ? () => SharePlus.instance.share(
                              ShareParams(text: _text.text),
                            )
                          : null,
                      icon: const Icon(Icons.share_outlined),
                    ),
                    FilledButton.icon(
                      onPressed: hasText && !_busy ? _save : null,
                      icon: const Icon(Icons.save_alt),
                      label: const Text('Save text'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
