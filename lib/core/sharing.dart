import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'workspace.dart';

Future<void> shareLocalFile(
  BuildContext context,
  File file,
  String name,
  String mime,
) async {
  final render = context.findRenderObject();
  final origin = render is RenderBox && render.hasSize
      ? render.localToGlobal(Offset.zero) & render.size
      : null;
  final staging = await Workspace.create();
  try {
    final copy = await file.copy('${staging.directory.path}/$name');
    if (!context.mounted) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(copy.path, mimeType: mime)],
        sharePositionOrigin: origin,
      ),
    );
  } finally {
    await staging.dispose();
  }
}
