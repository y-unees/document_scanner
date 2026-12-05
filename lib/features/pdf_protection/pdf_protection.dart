import 'dart:convert';

import 'package:flutter/services.dart';

const _protection = MethodChannel('app.scanflow/protection');

enum PdfProtectionFailure {
  incorrect('The current PDF password was not accepted.'),
  owner('Enter the owner password to change this PDF’s protection.'),
  signed('Changing protection invalidates digital signatures.'),
  invalid('Could not read this PDF.'),
  alreadyOpen('This PDF has no password protection.');

  const PdfProtectionFailure(this.message);
  final String message;
}

class PdfProtectionException implements Exception {
  const PdfProtectionException(this.failure);
  final PdfProtectionFailure failure;

  @override
  String toString() => failure.message;
}

String? pdfPasswordError(String password, String confirmation) {
  if (password.trim().isEmpty) return 'Enter a PDF password.';
  if (password != confirmation) return 'Passwords do not match.';
  if (password.contains('\u0000') || utf8.encode(password).length > 127) {
    return 'Use a password of at most 127 UTF-8 bytes.';
  }
  return null;
}

Future<String?> choosePdfCopy(String target) =>
    _protection.invokeMethod<String>('choose', {'path': target});

Future<int> openPdfWithPassword(String source, String password) async {
  final current = Uint8List.fromList(utf8.encode(password));
  try {
    if (current.length > 127 || current.contains(0)) {
      throw const FormatException('Enter a valid PDF password.');
    }
    final result = await _protection.invokeMethod<int>('inspect', {
      'path': source,
      'current': current,
    });
    if (result != null && result >= 0) return result;
    throw PdfProtectionException(
      result == -1
          ? PdfProtectionFailure.incorrect
          : PdfProtectionFailure.invalid,
    );
  } finally {
    current.fillRange(0, current.length, 0);
  }
}

Future<void> changePdfProtection(
  String source,
  String destination, {
  String currentPassword = '',
  String password = '',
  bool remove = false,
  bool acceptSignatureLoss = false,
}) async {
  final current = Uint8List.fromList(utf8.encode(currentPassword));
  final desired = Uint8List.fromList(utf8.encode(password));
  try {
    if (current.length > 127 ||
        current.contains(0) ||
        (!remove && pdfPasswordError(password, password) != null)) {
      throw const FormatException('Enter a valid PDF password.');
    }
    final result = await _protection.invokeMethod<int>('transform', {
      'path': source,
      'destination': destination,
      'current': current,
      'desired': desired,
      'remove': remove,
      'signed': acceptSignatureLoss,
    });
    if (result == 0) return;
    throw PdfProtectionException(switch (result) {
      1 => PdfProtectionFailure.incorrect,
      2 => PdfProtectionFailure.owner,
      3 => PdfProtectionFailure.signed,
      5 => PdfProtectionFailure.alreadyOpen,
      _ => PdfProtectionFailure.invalid,
    });
  } finally {
    current.fillRange(0, current.length, 0);
    desired.fillRange(0, desired.length, 0);
  }
}
