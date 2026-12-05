import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/image_processing.dart';
import '../../core/media_files.dart';
import '../../core/platform_files.dart';
import '../../core/subject_mask_editor.dart';
import '../../core/ui.dart';
import '../../core/workspace.dart';
import '../document_editor/preview_waveform.dart';
import '../document_library/library_store.dart' show cleanName;
import 'background_toolbar.dart';

const _segmentation = MethodChannel('app.scanflow/segmentation');
int _nextRequest = 0;

enum _Action { choose, reset }

final removeBackgroundPickerProvider = Provider<Future<XFile?> Function()>(
  (_) =>
      () => gallery.pickImage(source: ImageSource.gallery),
);

class RemoveBackgroundScreen extends ConsumerStatefulWidget {
  const RemoveBackgroundScreen({super.key});

  @override
  ConsumerState<RemoveBackgroundScreen> createState() =>
      _RemoveBackgroundScreenState();
}

class _RemoveBackgroundScreenState
    extends ConsumerState<RemoveBackgroundScreen> {
  Workspace? _workspace;
  Future<void>? _task;
  SubjectImage? _input;
  String? _source;
  String _name = 'ScanFlow-cutout.png';
  SubjectMaskEditor? _mask;
  BackgroundTool _tool = BackgroundTool.move;
  double _brush = .055;
  int _feather = 0;
  SubjectBackground? _background;
  Future<void>? _preview;
  int _previewVersion = 0;
  Offset? _cursor;
  int? _brushPointer;
  Uint8List? _after;
  int? _request;
  bool _showAfter = true;
  bool _working = false;
  bool _processing = false;
  bool _canCancel = false;
  bool _cancelled = false;

  bool get _active => mounted && !_cancelled;

  void _start(Future<void> Function() work) {
    if (_working) return;
    setState(() {
      _discardStroke();
      _working = true;
      _cancelled = false;
    });
    _task = _run(work);
  }

  Future<void> _run(Future<void> Function() work) async {
    try {
      await work();
    } catch (error) {
      if (mounted && !_cancelled) message(context, errorText(error));
    } finally {
      if (mounted) {
        setState(() {
          _working = _processing = _canCancel = false;
        });
      }
    }
  }

  Future<void> _pick() async {
    if (_mask != null &&
        (_mask!.canUndo ||
            _feather != 0 ||
            _backdrop != BackdropOption.transparent)) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace current image?'),
          content: const Text('Your edits will be lost.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (replace != true || !_active) return;
    }
    final photo = await ref.read(removeBackgroundPickerProvider)();
    if (photo == null || !_active) return;
    setState(() => _processing = _canCancel = true);
    final workspace = await Workspace.create();
    var adopted = false;
    try {
      final path = workspace.nextPath('source');
      await photo.saveTo(path);
      if (!_active) return;
      final input = await prepareSubjectImage(path);
      if (!_active) return;
      final previous = _workspace;
      setState(() {
        _workspace = workspace;
        _source = path;
        _input = input;
        _name = cleanName(
          '${photo.name.replaceFirst(RegExp(r'\.[^.]+$'), '')}-cutout',
          'png',
        );
        _after = null;
        _mask = null;
        _background = null;
        _feather = 0;
        _tool = BackgroundTool.move;
      });
      adopted = true;
      if (previous != null) unawaited(_disposeWorkspace(previous));
      await _remove();
    } finally {
      if (!adopted) await _disposeWorkspace(workspace);
    }
  }

  Future<void> _remove() async {
    final input = _input!;
    if (!_active) return;
    setState(() => _processing = _canCancel = true);
    final request = ++_nextRequest;
    _request = request;
    final Uint8List? alpha;
    try {
      alpha = await _segmentation.invokeMethod<Uint8List>('infer', {
        'id': request,
        'rgb': input.rgb,
      });
    } finally {
      _request = null;
    }
    if (!_active) return;
    if (alpha == null) {
      throw const FormatException(
        'The model did not return a foreground mask.',
      );
    }
    final editor = SubjectMaskEditor(alpha);
    final after = await renderSubjectPreview(input.original, editor.mask);
    if (!_active) return;
    setState(() {
      _mask = editor;
      _after = after;
      _showAfter = true;
    });
  }

  void _refresh() {
    _previewVersion++;
    _preview ??= _render().whenComplete(() => _preview = null);
  }

  Future<void> _render() async {
    while (mounted && _mask != null) {
      final version = _previewVersion;
      final input = _input!;
      try {
        final bytes = await renderSubjectPreview(
          input.original,
          _mask!.mask,
          background: _background,
          feather: _feather,
        );
        if (!mounted || !identical(_input?.original, input.original)) return;
        if (version != _previewVersion) continue;
        setState(() => _after = bytes);
      } catch (error) {
        if (!mounted) return;
        if (version != _previewVersion) continue;
        message(context, errorText(error));
      }
      return;
    }
  }

  void _edit(VoidCallback change) {
    setState(() {
      _discardStroke();
      change();
    });
    _refresh();
  }

  void _dab(Offset position, Size size) {
    _mask!.dab(
      position,
      size,
      radius: _brush,
      restore: _tool == BackgroundTool.restore,
    );
    setState(() => _cursor = position);
  }

  void _finishStroke({bool cancel = false}) {
    _mask!.finishStroke(cancel: cancel);
    setState(() {
      _brushPointer = null;
      _cursor = null;
    });
    if (!cancel) _refresh();
  }

  void _discardStroke() {
    if (_brushPointer == null) return;
    _mask?.finishStroke(cancel: true);
    _brushPointer = null;
    _cursor = null;
  }

  Future<void> _replaceBackground(BackdropOption selection) async {
    int? color;
    String? path;
    if (selection == BackdropOption.solid) {
      color = await showDialog<int>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Background color'),
          children: [
            for (final (value, label) in [
              (0xffffff, 'White'),
              (0x171717, 'Black'),
              (0xbdbdbd, 'Gray'),
              (0xf2e4cf, 'Cream'),
              (0xd4e5f2, 'Light blue'),
              (0xdbe9da, 'Light green'),
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, value),
                child: Row(
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: Color(0xff000000 | value),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(label),
                  ],
                ),
              ),
          ],
        ),
      );
      if (!mounted || color == null) return;
    } else if (selection == BackdropOption.image) {
      final photo = await gallery.pickImage(source: ImageSource.gallery);
      if (!mounted || photo == null) return;
      final staged = _workspace!.nextPath('replacement');
      try {
        await photo.saveTo(staged);
        await prepareSubjectImage(staged);
      } catch (_) {
        await File(staged).delete().catchError((Object _) => File(staged));
        rethrow;
      }
      if (!mounted) return;
      path = staged;
    }
    final previous = _background?.path;
    _edit(() {
      _showAfter = true;
      _background = (
        color: color,
        path: path,
        blur: selection == BackdropOption.blur,
      );
    });
    await _preview;
    if (previous != null) {
      final file = File(previous);
      if (await file.exists()) await file.delete();
    }
  }

  void _cancel() {
    setState(() {
      _cancelled = true;
      _canCancel = false;
      _processing = false;
    });
    unawaited(_cancelNative());
  }

  Future<void> _cancelNative() async {
    final request = _request;
    if (request == null) return;
    try {
      await _segmentation.invokeMethod<void>('cancel', {'id': request});
    } on PlatformException catch (error) {
      debugPrint('Cancel background removal: ${error.code}');
    }
  }

  Future<void> _export() async {
    final destination = _workspace!.nextPath('png');
    setState(() => _processing = true);
    try {
      await exportSubjectPng(
        _source!,
        destination,
        _mask!.mask,
        background: _background,
        feather: _feather,
      );
      if (!mounted) return;
      setState(() => _processing = false);
      final saved = await saveCopy(destination, _name, 'image/png');
      if (mounted && saved) message(context, 'PNG saved.');
    } finally {
      final file = File(destination);
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> _disposeWorkspace(Workspace workspace) async {
    try {
      await workspace.dispose();
    } on FileSystemException catch (error) {
      debugPrint('Cutout workspace cleanup: ${error.osError?.errorCode}');
    }
  }

  @override
  void dispose() {
    _cancelled = true;
    unawaited(_cancelNative());
    final workspace = _workspace;
    if (workspace != null) {
      unawaited(
        Future.wait([
          ?_task,
          ?_preview,
        ]).whenComplete(() => _disposeWorkspace(workspace)),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final input = _input;
    final after = _showAfter ? _after : null;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Remove BG')),
      body: ContentWidth(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (input == null)
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.layers_clear_outlined, size: 34),
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              onPressed: _working ? null : () => _start(_pick),
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('Choose image'),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Choose a photo with a clear subject.',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      )
                    else
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: ColoredBox(
                          color: colors.surfaceContainer,
                          child: InteractiveViewer(
                            key: ObjectKey(input.original),
                            maxScale: 5,
                            panEnabled: !_painting,
                            scaleEnabled: !_painting,
                            child: Center(
                              child: AspectRatio(
                                aspectRatio: input.width / input.height,
                                child: LayoutBuilder(
                                  builder: (context, bounds) {
                                    final size = bounds.biggest;
                                    return Listener(
                                      behavior: HitTestBehavior.opaque,
                                      onPointerDown: (event) {
                                        if (!_painting ||
                                            _brushPointer != null) {
                                          return;
                                        }
                                        _brushPointer = event.pointer;
                                        _dab(event.localPosition, size);
                                      },
                                      onPointerMove: (event) {
                                        if (_brushPointer == event.pointer) {
                                          _dab(event.localPosition, size);
                                        }
                                      },
                                      onPointerUp: (event) {
                                        if (_brushPointer == event.pointer) {
                                          _finishStroke();
                                        }
                                      },
                                      onPointerCancel: (event) {
                                        if (_brushPointer == event.pointer) {
                                          _finishStroke(cancel: true);
                                        }
                                      },
                                      child: CustomPaint(
                                        painter: _Checkerboard(
                                          colors.surfaceContainerHighest,
                                          colors.surfaceContainerLow,
                                        ),
                                        foregroundPainter: _cursor == null
                                            ? null
                                            : _BrushCursor(
                                                _cursor!,
                                                _brush * size.shortestSide,
                                              ),
                                        child: Image.memory(
                                          after ?? input.original,
                                          fit: BoxFit.contain,
                                          gaplessPlayback: true,
                                          semanticLabel: after == null
                                              ? 'Original image'
                                              : 'Processed image',
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Center(
                      child: IgnorePointer(
                        child: PreviewWaveform(waiting: _processing),
                      ),
                    ),
                  ],
                ),
              ),
              if (_mask != null && _showAfter)
                BackgroundToolbar(
                  tool: _tool,
                  brush: _brush,
                  feather: _feather,
                  backdrop: _backdrop,
                  onTool: _working
                      ? null
                      : (tool) => setState(() {
                          _discardStroke();
                          _tool = tool;
                        }),
                  onBrush: _working
                      ? null
                      : (value) => setState(() => _brush = value),
                  onFeather: _working
                      ? null
                      : (value) => _edit(() => _feather = value),
                  onBackdrop: _working
                      ? null
                      : (value) => _start(() => _replaceBackground(value)),
                ),
              if (input != null || _canCancel) _actions(),
            ],
          ),
        ),
      ),
    );
  }

  bool get _painting =>
      _mask != null && _showAfter && !_working && _tool.isBrush;

  BackdropOption get _backdrop => switch (_background) {
    (color: int _, path: _, blur: _) => BackdropOption.solid,
    (color: _, path: String _, blur: _) => BackdropOption.image,
    (color: _, path: _, blur: true) => BackdropOption.blur,
    _ => BackdropOption.transparent,
  };

  Widget _actions() {
    final mask = _mask;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 2,
        runSpacing: 2,
        children: [
          if (mask != null) ...[
            IconButton(
              tooltip: _showAfter ? 'Show original' : 'Show cutout',
              isSelected: !_showAfter,
              icon: const Icon(Icons.compare_outlined),
              onPressed: _working
                  ? null
                  : () => setState(() {
                      _discardStroke();
                      _showAfter = !_showAfter;
                    }),
            ),
            IconButton(
              tooltip: 'Undo mask edit',
              icon: const Icon(Icons.undo),
              onPressed: !_working && mask.canUndo
                  ? () => _edit(mask.undo)
                  : null,
            ),
            IconButton(
              tooltip: 'Redo mask edit',
              icon: const Icon(Icons.redo),
              onPressed: !_working && mask.canRedo
                  ? () => _edit(mask.redo)
                  : null,
            ),
          ],
          if (_canCancel)
            TextButton(
              onPressed: _cancel,
              child: const Text('Cancel processing'),
            )
          else if (_input != null)
            PopupMenuButton<_Action>(
              enabled: !_working,
              tooltip: 'Image options',
              onSelected: (choice) {
                switch (choice) {
                  case _Action.choose:
                    _start(_pick);
                  case _Action.reset:
                    _edit(mask!.reset);
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: _Action.choose,
                  child: ListTile(
                    leading: Icon(Icons.add_photo_alternate_outlined),
                    title: Text('Choose another image'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                if (mask != null)
                  const PopupMenuItem(
                    value: _Action.reset,
                    child: ListTile(
                      leading: Icon(Icons.restart_alt),
                      title: Text('Reset mask'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
              ],
            ),
          if (mask != null)
            FilledButton.icon(
              onPressed: _working ? null : () => _start(_export),
              icon: const Icon(Icons.save_alt),
              label: const Text('Export image'),
            )
          else if (_input != null && !_working)
            FilledButton(
              onPressed: () => _start(_remove),
              child: const Text('Retry removal'),
            ),
        ],
      ),
    );
  }
}

class _BrushCursor extends CustomPainter {
  const _BrushCursor(this.position, this.radius);
  final Offset position;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.black;
    canvas.drawCircle(position, radius, outline);
    outline
      ..strokeWidth = 1
      ..color = Colors.white;
    canvas.drawCircle(position, radius, outline);
  }

  @override
  bool shouldRepaint(_BrushCursor oldDelegate) =>
      position != oldDelegate.position || radius != oldDelegate.radius;
}

class _Checkerboard extends CustomPainter {
  const _Checkerboard(this.a, this.b);
  final Color a;
  final Color b;

  @override
  void paint(Canvas canvas, Size size) {
    const tile = 12.0;
    final bounds = Offset.zero & size;
    final paint = Paint()..color = a;
    canvas.drawRect(bounds, paint);
    paint.color = b;
    for (var y = 0; y * tile < size.height; y++) {
      for (var x = y % 2; x * tile < size.width; x += 2) {
        canvas.drawRect(
          Rect.fromLTWH(x * tile, y * tile, tile, tile).intersect(bounds),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Checkerboard oldDelegate) =>
      a != oldDelegate.a || b != oldDelegate.b;
}
