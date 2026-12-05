import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/platform_files.dart';
import '../../core/sharing.dart';
import '../../core/ui.dart';
import '../../core/workspace.dart';
import '../document_library/library_store.dart' show cleanName;
import 'pdf_protection.dart';

class PdfPasswordField extends StatefulWidget {
  const PdfPasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.enabled = true,
  });
  final TextEditingController controller;
  final String label;
  final bool enabled;

  @override
  State<PdfPasswordField> createState() => _PdfPasswordFieldState();
}

class _PdfPasswordFieldState extends State<PdfPasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: !_visible,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: widget.label,
        suffixIcon: IconButton(
          tooltip: _visible
              ? 'Hide ${widget.label.toLowerCase()}'
              : 'Show ${widget.label.toLowerCase()}',
          icon: Icon(
            _visible
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
          ),
          onPressed: widget.enabled
              ? () => setState(() => _visible = !_visible)
              : null,
        ),
      ),
    ),
  );
}

class ProtectPdfScreen extends StatefulWidget {
  const ProtectPdfScreen({super.key});

  @override
  State<ProtectPdfScreen> createState() => _ProtectPdfState();
}

class _ProtectPdfState extends State<ProtectPdfScreen> {
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  Future<Workspace>? _workspace;
  Future<void>? _task;
  String? _source;
  String? _name;
  String? _output;
  String? _outputName;
  String? _status;
  bool _busy = false;
  bool _remove = false;

  Future<void> _choose() async {
    setState(() => _busy = true);
    try {
      final workspace = await (_workspace ??= Workspace.create());
      final path = workspace.nextPath('pdf');
      final name = await choosePdfCopy(path);
      if (!mounted || name == null) return;
      final old = [_source, _output];
      setState(() {
        _source = path;
        _name = name;
        _output = _outputName = _status = null;
        _clearPasswords();
      });
      for (final file in old.whereType<String>()) {
        await File(file).delete();
      }
    } catch (error) {
      if (mounted) setState(() => _status = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change() async {
    final error = _remove
        ? null
        : pdfPasswordError(_password.text, _confirmation.text);
    if (error != null) {
      setState(() => _status = error);
      return;
    }
    setState(() {
      _busy = true;
      _status = null;
    });
    String? pending;
    try {
      final workspace = await _workspace!;
      final destination = pending = workspace.nextPath('pdf');
      final current = _current.text;
      final desired = _password.text;
      Future<void> write({bool signed = false}) => changePdfProtection(
        _source!,
        destination,
        currentPassword: current,
        password: desired,
        remove: _remove,
        acceptSignatureLoss: signed,
      );
      try {
        await write();
      } on PdfProtectionException catch (error) {
        if (error.failure != PdfProtectionFailure.signed || !mounted) rethrow;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('PDF contains digital signatures'),
            content: const Text(
              'Changing protection invalidates the signatures in the new copy.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Continue'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
        await write(signed: true);
      }
      if (!mounted) return;
      final previous = _output;
      setState(() {
        _output = destination;
        _outputName = cleanName(
          '${_name!.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '')}-${_remove ? 'unlocked' : 'protected'}',
          'pdf',
        );
        _status = _remove
            ? 'Password protection removed from the copy.'
            : 'AES-256 protected copy ready.';
      });
      pending = null;
      if (previous != null) await File(previous).delete();
    } catch (error) {
      if (mounted) setState(() => _status = errorText(error));
    } finally {
      if (pending != null && await File(pending).exists()) {
        await File(pending).delete();
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _clearPasswords();
        });
      }
    }
  }

  Future<void> _inspect() async {
    setState(() => _busy = true);
    try {
      final pages = await openPdfWithPassword(_source!, _current.text);
      if (mounted) {
        setState(
          () =>
              _status = 'PDF opened · $pages ${pages == 1 ? 'page' : 'pages'}',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _status = errorText(error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _clearPasswords();
        });
      }
    }
  }

  Future<void> _export({bool share = false}) async {
    setState(() => _busy = true);
    try {
      if (share) {
        await shareLocalFile(
          context,
          File(_output!),
          _outputName!,
          'application/pdf',
        );
      } else if (await saveCopy(_output!, _outputName!, 'application/pdf')) {
        if (mounted) message(context, 'PDF saved.');
      }
    } catch (error) {
      if (mounted) message(context, errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clearPasswords() {
    for (final field in [_current, _password, _confirmation]) {
      field.clear();
    }
  }

  @override
  void dispose() {
    _clearPasswords();
    for (final field in [_current, _password, _confirmation]) {
      field.dispose();
    }
    final workspace = _workspace;
    if (workspace != null) {
      unawaited(
        (_task ?? Future<void>.value()).whenComplete(
          () async => (await workspace).dispose(),
        ),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Protect PDF')),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _task = _choose(),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Choose PDF'),
            ),
            if (_name case final name?) ...[
              Text(name, style: Theme.of(context).textTheme.titleMedium),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Remove password protection'),
                value: _remove,
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                        _remove = value;
                        _clearPasswords();
                      }),
              ),
              PdfPasswordField(
                controller: _current,
                label: 'Current password',
                enabled: !_busy,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy ? null : () => _task = _inspect(),
                  icon: const Icon(Icons.lock_open_outlined),
                  label: const Text('Open with password'),
                ),
              ),
              if (!_remove) ...[
                PdfPasswordField(
                  controller: _password,
                  label: 'New password',
                  enabled: !_busy,
                ),
                PdfPasswordField(
                  controller: _confirmation,
                  label: 'Confirm password',
                  enabled: !_busy,
                ),
                const Text('Keep the password. ScanFlow cannot recover it.'),
              ],
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _busy ? null : () => _task = _change(),
                child: Text(_remove ? 'Remove protection' : 'Protect copy'),
              ),
            ],
            if (_busy) const LinearProgressIndicator(),
            if (_status case final status?)
              Semantics(liveRegion: true, child: Text(status)),
            if (_output != null)
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Share PDF',
                    icon: const Icon(Icons.share_outlined),
                    onPressed: _busy
                        ? null
                        : () => _task = _export(share: true),
                  ),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _task = _export(),
                    icon: const Icon(Icons.save_alt),
                    label: const Text('Save PDF copy'),
                  ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}
