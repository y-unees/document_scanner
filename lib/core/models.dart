import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../features/scanner/document_geometry.dart' show Boundary;
import 'document_cleanup.dart';

enum DocFilter {
  original('Original'),
  color('Enhanced Color'),
  gray('Grayscale'),
  binary('Black and White'),
  contrast('High Contrast'),
  shadow('Shadow Reduction'),
  cleanPaper('Clean Paper'),
  inkBoost('Ink Boost'),
  whiteboard('Whiteboard');

  const DocFilter(this.label);
  final String label;
}

enum PdfQuality {
  low('Compact', 1200, 67),
  standard('Standard', 2400, 84),
  high('High', null, 95);

  const PdfQuality(this.label, this.maxEdge, this.jpegQuality);
  final String label;
  final int? maxEdge;
  final int jpegQuality;
}

enum Paper {
  a4('A4'),
  letter('Letter'),
  original('Original image');

  const Paper(this.label);
  final String label;
}

enum PhotoFormat {
  jpg('JPEG'),
  png('PNG');

  const PhotoFormat(this.label);
  final String label;
}

const fullCrop = [Offset.zero, Offset(1, 0), Offset(1, 1), Offset(0, 1)];

class ScanPage {
  const ScanPage(
    this.source,
    this.thumbnail,
    this.crop,
    this.filter, {
    this.turns = 0,
    this.suggestion,
    this.cleanup,
  });
  final String source;
  final String thumbnail;
  final List<Offset> crop;
  final DocFilter filter;
  final int turns;
  final Boundary? suggestion;
  final CleanupEdit? cleanup;

  ScanPage withCleanup(CleanupEdit? value) => ScanPage(
    source,
    thumbnail,
    crop,
    filter,
    turns: turns,
    suggestion: suggestion,
    cleanup: value,
  );

  ScanPage edit({List<Offset>? crop, DocFilter? filter, int? turns}) =>
      ScanPage(
        source,
        thumbnail,
        crop ?? this.crop,
        filter ?? this.filter,
        turns: turns ?? this.turns,
        suggestion: crop == null ? suggestion : null,
        cleanup: crop == null || listEquals(crop, this.crop) ? cleanup : null,
      );
}

enum Adjustment {
  brightness('Brightness'),
  contrast('Contrast'),
  sharpness('Sharpness'),
  saturation('Saturation'),
  exposure('Exposure'),
  noise('Noise reduction');

  const Adjustment(this.label);
  final String label;
  bool get positiveOnly => this == sharpness || this == noise;
}
