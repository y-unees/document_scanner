import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models.dart';

final preferencesProvider =
    AsyncNotifierProvider<PreferencesController, Preferences>(
      PreferencesController.new,
    );

class Preferences {
  const Preferences({
    this.theme = ThemeMode.system,
    this.filter = DocFilter.color,
    this.quality = PdfQuality.standard,
    this.paper = Paper.a4,
    this.format = PhotoFormat.jpg,
  });
  final ThemeMode theme;
  final DocFilter filter;
  final PdfQuality quality;
  final Paper paper;
  final PhotoFormat format;
}

class PreferencesController extends AsyncNotifier<Preferences> {
  late final _store = SharedPreferencesAsync();

  @override
  Future<Preferences> build() async {
    final values = await _store.getAll();
    T read<T extends Enum>(List<T> options, String key, T fallback) =>
        options.where((option) => option.name == values[key]).firstOrNull ??
        fallback;
    return Preferences(
      theme: read(ThemeMode.values, 'theme', ThemeMode.system),
      filter: read(DocFilter.values, 'filter', DocFilter.color),
      quality: read(PdfQuality.values, 'quality', PdfQuality.standard),
      paper: read(Paper.values, 'paper', Paper.a4),
      format: read(PhotoFormat.values, 'format', PhotoFormat.jpg),
    );
  }

  Future<void> set(String key, Enum value) async {
    await _store.setString(key, value.name);
    ref.invalidateSelf();
  }
}
