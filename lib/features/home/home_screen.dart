import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/ui.dart';
import '../../core/design.dart';
import '../document_editor/draft_store.dart';
import '../document_library/library_screen.dart';
import '../document_library/library_store.dart';
import '../scanner/document_acquisition.dart';

const _quickTools = [
  (label: 'QR Scanner', icon: Icons.qr_code_scanner, route: '/qr'),
  (label: 'Extract Text', icon: Icons.text_fields, route: '/ocr'),
  (label: 'Image Tools', icon: Icons.tune_outlined, route: '/image-tools'),
  (label: 'Protect PDF', icon: Icons.lock_outline, route: '/protect-pdf'),
];

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(libraryProvider);
    final drafts = ref.watch(draftsProvider).value ?? const <DraftSummary>[];
    final launching = ref.watch(documentLaunchProvider);
    final launcher = ref.read(documentLaunchProvider.notifier);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.document_scanner_outlined, size: 24),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                'ScanFlow',
                style: theme.textTheme.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: () => context.go('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            ScanDesign.gutter,
            20,
            ScanDesign.gutter,
            24,
          ),
          children: [
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(90),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
              ),
              onPressed: launching
                  ? null
                  : () => launcher.open(context, camera: true),
              child: Row(
                children: [
                  const Icon(Icons.document_scanner_outlined, size: 27),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Scan Document',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: theme.colorScheme.onPrimary,
                      ),
                    ),
                  ),
                  const Icon(Icons.arrow_forward, size: 20),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _HomeAction(
                    Icons.collections_outlined,
                    'Import Images',
                    launching ? null : () => launcher.open(context),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _HomeAction(
                    Icons.auto_fix_high,
                    'Enhance Photo',
                    () => context.push('/enhance'),
                  ),
                ),
              ],
            ),
            if (drafts.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text(
                'Continue Unfinished Scan',
                style: theme.textTheme.titleMedium,
              ),
              for (final draft in drafts)
                _DraftTile(draft: draft, disabled: launching),
            ],
            const SizedBox(height: 24),
            Text('Quick Tools', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            const _QuickTools(),
            const SizedBox(height: 32),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Recent documents',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: () => context.go('/documents'),
                  child: const Text('View all'),
                ),
              ],
            ),
            recent.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Text(errorText(error)),
              data: (items) => items.isEmpty
                  ? const Notice(
                      Icons.description_outlined,
                      'No documents yet',
                      'Your saved scans and enhanced photos will appear here.',
                    )
                  : Column(
                      children: [
                        for (final item in items.take(5))
                          LibraryTile(item: item),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickTools extends StatelessWidget {
  const _QuickTools();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final columns = ((constraints.maxWidth + gap) / (72 * scale + gap))
            .floor()
            .clamp(1, 4);
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          key: const ValueKey('quick-tools-grid'),
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final tool in _quickTools)
              SizedBox(
                width: width,
                height: 46 + 32 * scale,
                child: Material(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => context.push(tool.route),
                    child: Semantics(
                      button: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(tool.icon, size: 23),
                            const SizedBox(height: 5),
                            Text(
                              tool.label,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelMedium,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _DraftTile extends ConsumerWidget {
  const _DraftTile({required this.draft, required this.disabled});
  final DraftSummary draft;
  final bool disabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final time = draft.modified.toLocal();
    final labels = MaterialLocalizations.of(context);
    final pages = draft.pages == 1 ? '1 page' : '${draft.pages} pages';
    final name = draft.name?.trim();
    return Card(
      margin: const EdgeInsets.only(top: 8),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: const Icon(Icons.restore),
        title: Text(
          draft.unreviewed
              ? 'Captured pages'
              : (name == null || name.isEmpty ? 'Unfinished scan' : name),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '$pages · ${labels.formatShortDate(time)} · ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(time))}',
        ),
        onTap: disabled
            ? null
            : () {
                final launcher = ref.read(documentLaunchProvider.notifier);
                if (draft.unreviewed) {
                  launcher.open(context, captureId: draft.id);
                } else {
                  launcher.resume(context, draft.id);
                }
              },
        trailing: IconButton(
          tooltip: 'Delete draft',
          icon: const Icon(Icons.delete_outline),
          onPressed: disabled
              ? null
              : () async {
                  final store = ref.read(draftStoreProvider.future);
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Delete unfinished scan?'),
                      content: const Text(
                        'This deletes the draft and its unsaved edits.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Delete'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true || !context.mounted) return;
                  try {
                    await (await store).delete(draft.id);
                  } catch (error) {
                    if (context.mounted) {
                      message(
                        context,
                        'Could not delete this draft. ${errorText(error)}',
                      );
                    }
                  }
                },
        ),
      ),
    );
  }
}

class _HomeAction extends StatelessWidget {
  const _HomeAction(this.icon, this.label, this.tap);
  final IconData icon;
  final String label;
  final VoidCallback? tap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: tap,
    style: OutlinedButton.styleFrom(
      alignment: Alignment.centerLeft,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      padding: const EdgeInsets.all(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Icon(icon, size: 22), const SizedBox(height: 12), Text(label)],
    ),
  );
}
