import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../core/platform_files.dart';
import '../../core/ui.dart';

const _previewUnavailable = Notice(
  Icons.picture_as_pdf_outlined,
  'Preview unavailable',
  'This PDF page could not be displayed.',
);

class PdfViewer extends StatefulWidget {
  const PdfViewer({required this.file, required this.pages, super.key});
  final File file;
  final int pages;

  @override
  State<PdfViewer> createState() => _PdfViewerState();
}

class _PdfViewerState extends State<PdfViewer> {
  var _page = 0;
  late final _bytes = widget.file.readAsBytes();
  late Future<Uint8List> _preview = _render(0);

  Future<Uint8List> _render(int page) async {
    if (Platform.isAndroid) return renderPdfPage(widget.file.path, page);
    final raster = await Printing.raster(
      await _bytes,
      pages: [page],
      dpi: 72,
    ).first;
    return raster.toPng();
  }

  void _navigate(int page) {
    setState(() {
      _page = page;
      _preview = _render(page);
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: FutureBuilder<Uint8List>(
          future: _preview,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return const Center(child: _previewUnavailable);
            }
            return InteractiveViewer(
              key: ValueKey(_page),
              child: Center(
                child: Image.memory(
                  snapshot.data!,
                  fit: BoxFit.contain,
                  semanticLabel: 'PDF page ${_page + 1}',
                  errorBuilder: (_, _, _) => _previewUnavailable,
                ),
              ),
            );
          },
        ),
      ),
      if (widget.pages > 1)
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: 'Previous page',
              onPressed: _page > 0 ? () => _navigate(_page - 1) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Text(
              '${_page + 1} / ${widget.pages}',
              semanticsLabel: 'Page ${_page + 1} of ${widget.pages}',
            ),
            IconButton(
              tooltip: 'Next page',
              onPressed: _page + 1 < widget.pages
                  ? () => _navigate(_page + 1)
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
    ],
  );
}
