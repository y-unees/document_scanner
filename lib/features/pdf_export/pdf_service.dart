import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/image_processing.dart';
import '../../core/models.dart';
import '../ocr/ocr_service.dart';

typedef PdfOptions = ({Paper paper, PdfQuality quality, double marginMm});

enum PdfOrientation {
  automatic('Auto'),
  portrait('Portrait'),
  landscape('Landscape');

  const PdfOrientation(this.label);
  final String label;
}

Future<void> exportPdf(
  List<ScanPage> pages,
  PdfOptions options,
  String destination, {
  PdfOrientation orientation = PdfOrientation.automatic,
  List<OcrPage>? textLayer,
}) => compute(_exportPdf, (
  pages: pages,
  options: options,
  destination: destination,
  orientation: orientation,
  textLayer: textLayer,
));

PdfRect mapOcrBox(OcrWord word, OcrPage page, PdfPoint image) {
  final sx = image.x / page.width;
  final sy = image.y / page.height;
  return PdfRect(
    word.box.left * sx,
    image.y - word.box.bottom * sy,
    word.box.width * sx,
    word.box.height * sy,
  );
}

void _paintSearchableText(
  PdfGraphics canvas,
  PdfFont font,
  OcrPage page,
  PdfPoint image,
) {
  for (final word in page.words) {
    if (!canEncodeSearchableWord(word.text)) continue;
    final target = mapOcrBox(word, page, image);
    final metrics = font.stringMetrics(word.text);
    final size = target.height / (font.ascent - font.descent);
    final width = metrics.advanceWidth * size;
    if (size <= 0 || width <= 0) continue;
    canvas.drawString(
      font,
      size,
      word.text,
      target.left,
      target.bottom - font.descent * size,
      scale: target.width / width,
      mode: PdfTextRenderingMode.invisible,
    );
  }
}

bool canEncodeSearchableWord(String text) =>
    text.isNotEmpty &&
    text.codeUnits.every(
      (value) => value >= 32 && value <= 126 || value >= 160 && value <= 255,
    );

PdfPageFormat pageFormat(
  PdfOptions options,
  int width,
  int height, {
  PdfOrientation orientation = PdfOrientation.automatic,
}) {
  const pointsPerPixel = 72 / 96;
  final base = switch (options.paper) {
    Paper.a4 => PdfPageFormat.a4,
    Paper.letter => PdfPageFormat.letter,
    Paper.original => PdfPageFormat(
      width * pointsPerPixel,
      height * pointsPerPixel,
    ),
  };
  final oriented = switch (orientation) {
    PdfOrientation.automatic => width > height ? base.landscape : base.portrait,
    PdfOrientation.portrait => base.portrait,
    PdfOrientation.landscape => base.landscape,
  };
  final margin = options.marginMm * PdfPageFormat.mm;
  if (options.paper == Paper.original) {
    return PdfPageFormat(
      oriented.width + 2 * margin,
      oriented.height + 2 * margin,
      marginAll: margin,
    );
  }
  return PdfPageFormat(oriented.width, oriented.height, marginAll: margin);
}

Future<void> _exportPdf(
  ({
    List<ScanPage> pages,
    PdfOptions options,
    String destination,
    PdfOrientation orientation,
    List<OcrPage>? textLayer,
  })
  task,
) async {
  if (task.pages.isEmpty) {
    throw const FormatException('Add at least one page before exporting.');
  }
  final textLayer = task.textLayer;
  if (textLayer != null && textLayer.length != task.pages.length) {
    throw const FormatException(
      'Searchable text must match the exported pages.',
    );
  }
  final pdf = pw.Document(creator: 'ScanFlow');
  final font = textLayer == null ? null : PdfFont.helvetica(pdf.document);
  for (final (index, page) in task.pages.indexed) {
    final originalPaper = task.options.paper == Paper.original;
    final rendered = renderDocument(
      page,
      originalPaper ? null : task.options.quality.maxEdge,
    );
    final format = pageFormat(
      task.options,
      rendered.width,
      rendered.height,
      orientation: task.orientation,
    );
    final edge = task.options.quality.maxEdge;
    final longest = math.max(rendered.width, rendered.height);
    final image = edge == null || longest <= edge
        ? rendered
        : img.copyResize(
            rendered,
            width: math.max(1, (rendered.width * edge / longest).round()),
            height: math.max(1, (rendered.height * edge / longest).round()),
            interpolation: img.Interpolation.average,
          );
    final jpeg = pw.MemoryImage(
      Uint8List.fromList(
        img.encodeJpg(image, quality: task.options.quality.jpegQuality),
      ),
    );
    final imageWidget = pw.Image(jpeg, fit: pw.BoxFit.contain);
    final text = textLayer?[index];
    pdf.addPage(
      pw.Page(
        pageFormat: format,
        build: (_) => pw.Center(
          child: text == null
              ? imageWidget
              : pw.CustomPaint(
                  child: imageWidget,
                  foregroundPainter: (canvas, size) =>
                      _paintSearchableText(canvas, font!, text, size),
                ),
        ),
      ),
    );
  }
  await File(task.destination).writeAsBytes(await pdf.save(), flush: true);
}
