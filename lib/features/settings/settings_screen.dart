import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_info.dart';
import '../../core/design.dart';
import '../../core/models.dart';
import '../../core/ui.dart';
import '../../core/workspace.dart';
import '../document_library/library_store.dart';
import 'preferences.dart';

final _cacheProvider = FutureProvider.autoDispose<int>(
  (ref) => Workspace.cacheSize(),
);

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(preferencesProvider);
    final library = ref.watch(libraryProvider);
    final cache = ref.watch(_cacheProvider);

    Future<void> save(String key, Enum next) async {
      try {
        await ref.read(preferencesProvider.notifier).set(key, next);
      } catch (error) {
        if (context.mounted) message(context, errorText(error));
      }
    }

    Future<void> chooseFilter(DocFilter current) async {
      final next = await showModalBottomSheet<DocFilter>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final filter in DocFilter.values)
                ListTile(
                  title: Text(filter.label),
                  selected: filter == current,
                  trailing: filter == current ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(context, filter),
                ),
            ],
          ),
        ),
      );
      if (next != null && context.mounted) await save('filter', next);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ContentWidth(
        child: preferences.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text(errorText(error))),
          data: (value) => ListView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            children: [
              FieldSection(
                'Appearance',
                child: OptionBar(
                  values: ThemeMode.values,
                  selected: value.theme,
                  label: (mode) =>
                      mode.name[0].toUpperCase() + mode.name.substring(1),
                  onChanged: (mode) => save('theme', mode),
                ),
              ),
              FieldSection(
                'Scanning',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Document filter'),
                  subtitle: Text(value.filter.label),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => chooseFilter(value.filter),
                ),
              ),
              FieldSection(
                'PDF export',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OptionBar(
                      values: PdfQuality.values,
                      selected: value.quality,
                      label: (v) => v.label,
                      onChanged: (v) => save('quality', v),
                    ),
                    const SizedBox(height: 12),
                    PaperPicker(
                      selected: value.paper,
                      onChanged: (v) => save('paper', v),
                    ),
                  ],
                ),
              ),
              FieldSection(
                'Photo export',
                child: OptionBar(
                  values: PhotoFormat.values,
                  selected: value.format,
                  label: (v) => v.label,
                  onChanged: (v) => save('format', v),
                ),
              ),
              Text('Storage', style: Theme.of(context).textTheme.titleMedium),
              ListTile(
                leading: const Icon(Icons.storage_outlined),
                title: const Text('Library storage'),
                subtitle: Text(
                  library.when(
                    data: (items) =>
                        '${items.length} files · ${displaySize(items.fold(0, (sum, item) => sum + item.bytes))}',
                    loading: () => 'Checking storage…',
                    error: (_, _) => 'Storage unavailable',
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('Clear temporary cache'),
                subtitle: Text(
                  cache.when(
                    data: displaySize,
                    loading: () => 'Checking…',
                    error: (_, _) => 'Size unavailable',
                  ),
                ),
                onTap: () async {
                  try {
                    await Workspace.clearInactive();
                    if (!context.mounted) return;
                    ref.invalidate(_cacheProvider);
                    message(context, 'Temporary cache cleared');
                  } catch (error) {
                    if (context.mounted) message(context, errorText(error));
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.help_outline),
                title: const Text('Help & User Guide'),
                onTap: () => context.push('/help'),
              ),
              const AboutListTile(
                icon: Icon(Icons.info_outline),
                applicationName: 'ScanFlow',
                applicationVersion: appVersion,
                aboutBoxChildren: [
                  Text('Scan documents and enhance photos on your device.'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
