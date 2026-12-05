import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/design.dart';
import '../../core/sharing.dart';
import '../../core/ui.dart';
import '../../core/workspace.dart';
import '../document_library/library_store.dart';
import '../document_editor/draft_store.dart';
import '../ocr/ocr_service.dart';
import '../pdf_protection/pdf_protection.dart';
import '../pdf_protection/protect_pdf_screen.dart';
import '../settings/preferences.dart';
import 'pdf_service.dart';
import 'pdf_viewer.dart';

class PdfExportRequest {
  const PdfExportRequest(this.pages, this.draft);
  final List<ScanPage> pages;
  final DraftJournal? draft;
}

class ExportScreen extends ConsumerStatefulWidget {
  const ExportScreen({required this.request, super.key});
  final PdfExportRequest request;
  List<ScanPage> get pages => request.pages;

  @override
  ConsumerState<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends ConsumerState<ExportScreen> {
  late final _savedOptions = widget.request.draft?.export ?? {};
  late final _name = TextEditingController(
    text:
        (_savedOptions['name'] as String?) ??
        'Scan ${DateTime.now().toIso8601String().substring(0, 10)}',
  );
  late final _defaults =
      ref.read(preferencesProvider).value ?? const Preferences();
  late Paper _paper =
      Paper.values.asNameMap()[_savedOptions['paper']] ?? _defaults.paper;
  late PdfQuality _quality =
      PdfQuality.values.asNameMap()[_savedOptions['quality']] ??
      _defaults.quality;
  late PdfOrientation _orientation =
      PdfOrientation.values.asNameMap()[_savedOptions['orientation']] ??
      PdfOrientation.automatic;
  late double _margin =
      (_savedOptions['margin'] as num?)?.toDouble().clamp(0, 24) ?? 8;
  bool _busy = false;
  bool _protected = false;
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  String? _passwordError;
  late bool _searchable = _savedOptions['searchable'] == true;
  String? _recognitionError;
  OcrJob? _ocrJob;
  int _ocrPage = 0;
  Future<Workspace>? _workspace;

  void _rememberOptions() => widget.request.draft?.updateExport({
    'name': _name.text,
    'paper': _paper.name,
    'quality': _quality.name,
    'orientation': _orientation.name,
    'margin': _margin,
    'searchable': _searchable,
  });

  void _changeOption(VoidCallback change) {
    setState(change);
    _rememberOptions();
  }

  Future<void> _preview({bool imageOnly = false}) async {
    if (_busy) return;
    final protect = _protected;
    final validation = protect
        ? pdfPasswordError(_password.text, _confirmation.text)
        : null;
    if (validation != null) {
      setState(() => _passwordError = validation);
      return;
    }
    _rememberOptions();
    setState(() {
      _busy = true;
      _recognitionError = null;
      _passwordError = null;
    });
    File? file;
    File? secured;
    try {
      final text = _searchable && !imageOnly ? await _recognizePages() : null;
      if (!mounted || (_searchable && !imageOnly && text == null)) return;
      final workspace = await (_workspace ??= Workspace.create());
      file = File(workspace.nextPath('pdf'));
      await exportPdf(
        widget.pages,
        (paper: _paper, quality: _quality, marginMm: _margin),
        file.path,
        orientation: _orientation,
        textLayer: text,
      );
      if (!mounted) return;
      if (protect) {
        secured = File(workspace.nextPath('pdf'));
        await changePdfProtection(
          file.path,
          secured.path,
          password: _password.text,
        );
        if (!mounted) return;
        _clearPasswords();
      }
      final name = cleanName(_name.text, 'pdf');
      final output = secured ?? file;
      final saved = await Navigator.of(context).push<LibraryItem>(
        MaterialPageRoute(
          builder: (_) => _SavePreview(
            file: file!,
            output: output,
            name: name,
            pages: widget.pages.length,
            protected: protect,
          ),
        ),
      );
      if (saved != null && mounted) {
        try {
          await widget.request.draft?.clear();
        } catch (error) {
          printDraftError(error);
          if (mounted) {
            message(
              context,
              'The PDF was saved. The draft could not be cleared.',
            );
          }
        }
        if (!mounted) return;
        if (protect) {
          context.go('/documents');
        } else {
          context.pushReplacement('/file', extra: saved);
        }
      }
    } catch (error) {
      if (mounted) {
        message(context, 'Could not build the PDF. ${errorText(error)}');
      }
    } finally {
      for (final temporary in [file, secured].whereType<File>()) {
        try {
          if (await temporary.exists()) await temporary.delete();
        } catch (error) {
          debugPrint('Export cache cleanup: $error');
        }
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _clearPasswords();
        });
      }
    }
  }

  Future<List<OcrPage>?> _recognizePages() async {
    final job = OcrJob();
    setState(() {
      _ocrJob = job;
      _ocrPage = 1;
    });
    final service = ref.read(ocrServiceProvider);
    final result = <OcrPage>[];
    try {
      for (final (index, page) in widget.pages.indexed) {
        job.check();
        setState(() => _ocrPage = index + 1);
        result.add(
          await service.recognize(
            (path: page.source, page: page),
            OcrLanguage.english,
            job,
          ),
        );
      }
      job.check();
      if (!result.any(
        (page) => page.words.any((word) => canEncodeSearchableWord(word.text)),
      )) {
        throw const FormatException('No searchable words were found.');
      }
      return result;
    } on OcrCancelled {
      return null;
    } catch (error) {
      if (mounted && !job.cancelled) {
        setState(() => _recognitionError = errorText(error));
      }
      return null;
    } finally {
      if (mounted) setState(() => _ocrJob = null);
    }
  }

  @override
  void dispose() {
    final job = _ocrJob;
    if (job != null) unawaited(job.cancel());
    _name.dispose();
    _clearPasswords();
    _password.dispose();
    _confirmation.dispose();
    final workspace = _workspace;
    if (workspace != null) {
      unawaited(
        workspace
            .then((value) => value.dispose())
            .catchError((Object error) => debugPrint('Export cleanup: $error')),
      );
    }
    super.dispose();
  }

  void _clearPasswords() {
    _password.clear();
    _confirmation.clear();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Export PDF')),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.all(ScanDesign.gutter),
          children: [
            Text(
              '${widget.pages.length} page${widget.pages.length == 1 ? '' : 's'}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              enabled: !_busy,
              onChanged: (_) => _rememberOptions(),
              decoration: const InputDecoration(
                labelText: 'Filename',
                suffixText: '.pdf',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            FieldSection(
              'Page size',
              child: PaperPicker(
                selected: _paper,
                onChanged: _busy
                    ? null
                    : (value) => _changeOption(() => _paper = value),
              ),
            ),
            FieldSection(
              'Orientation',
              child: OptionBar<PdfOrientation>(
                values: PdfOrientation.values,
                selected: _orientation,
                label: (value) => value.label,
                onChanged: _busy
                    ? null
                    : (value) => _changeOption(() => _orientation = value),
              ),
            ),
            FieldSection(
              'Quality',
              child: OptionBar<PdfQuality>(
                values: PdfQuality.values,
                selected: _quality,
                label: (value) => value.label,
                onChanged: _busy
                    ? null
                    : (value) => _changeOption(() => _quality = value),
              ),
            ),
            Text('Margins · ${_margin.round()} mm'),
            Slider(
              value: _margin,
              min: 0,
              max: 24,
              divisions: 24,
              label: '${_margin.round()} mm',
              onChanged: _busy
                  ? null
                  : (value) => _changeOption(() => _margin = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Searchable text'),
              subtitle: const Text('English text layer'),
              value: _searchable,
              onChanged: _busy
                  ? null
                  : (value) => _changeOption(() {
                      _searchable = value;
                      _recognitionError = null;
                    }),
            ),
            if (_recognitionError case final error?) ...[
              Text(error),
              TextButton(
                onPressed: _busy ? null : () => _preview(imageOnly: true),
                child: const Text('Export image-only PDF'),
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Password protection'),
              subtitle: const Text('AES-256'),
              value: _protected,
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                      _protected = value;
                      _passwordError = null;
                      if (!value) _clearPasswords();
                    }),
            ),
            if (_protected) ...[
              PdfPasswordField(
                controller: _password,
                label: 'PDF password',
                enabled: !_busy,
              ),
              PdfPasswordField(
                controller: _confirmation,
                label: 'Confirm password',
                enabled: !_busy,
              ),
              const Text('Keep the password. ScanFlow cannot recover it.'),
              if (_passwordError case final error?)
                Semantics(liveRegion: true, child: Text(error)),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : _preview,
              icon: const Icon(Icons.preview_outlined),
              label: Text(_busy ? 'Building PDF…' : 'Preview PDF'),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
            if (_ocrJob case final job?) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  job.cancelled
                      ? 'Cancelling…'
                      : 'Recognizing page $_ocrPage of ${widget.pages.length}',
                ),
              ),
              TextButton(
                onPressed: job.cancelled
                    ? null
                    : () => setState(() => unawaited(job.cancel())),
                child: const Text('Cancel recognition'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _SavePreview extends ConsumerStatefulWidget {
  const _SavePreview({
    required this.file,
    required this.output,
    required this.name,
    required this.pages,
    required this.protected,
  });
  final File file;
  final File output;
  final String name;
  final int pages;
  final bool protected;

  @override
  ConsumerState<_SavePreview> createState() => _SavePreviewState();
}

class _SavePreviewState extends ConsumerState<_SavePreview> {
  var _saving = false;
  late final _length = widget.output.length();

  Future<void> _share() async {
    setState(() => _saving = true);
    try {
      await shareLocalFile(
        context,
        widget.output,
        widget.name,
        'application/pdf',
      );
    } catch (error) {
      if (mounted) message(context, errorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final saved = await ref
          .read(libraryProvider.notifier)
          .save(widget.output, widget.name, 'pdf', pages: widget.pages);
      if (mounted) {
        message(context, '${saved.name} saved to Documents');
        Navigator.of(context).pop(saved);
      }
    } catch (error) {
      if (mounted) {
        message(context, 'Could not save the PDF. ${errorText(error)}');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('PDF preview'),
        actions: [
          IconButton(
            tooltip: 'Share PDF',
            onPressed: _saving ? null : _share,
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
      body: PdfViewer(file: widget.file, pages: widget.pages),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FutureBuilder<int>(
                future: _length,
                builder: (context, snapshot) => snapshot.hasData
                    ? Text(
                        '${widget.pages} ${widget.pages == 1 ? 'page' : 'pages'} · ${displaySize(snapshot.data!)}',
                        textAlign: TextAlign.center,
                      )
                    : const SizedBox.shrink(),
              ),
              if (widget.protected)
                const Text(
                  'Saved and shared copies require the PDF password.',
                  textAlign: TextAlign.center,
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Saving…' : 'Save to Documents'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
