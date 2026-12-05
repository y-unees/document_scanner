import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../core/ui.dart';
import 'help_content.dart';

String helpTopicPath(String id) => '/help/topic/$id';
String helpArticlePath(String id) => '/help/article/$id';

/// `/help`, `/help/topic/:id` and `/help/article/:id`. Unknown ids go back to
/// the hub.
final helpRoute = GoRoute(
  path: '/help',
  builder: (_, _) => const HelpScreen(),
  routes: [
    GoRoute(
      path: 'topic/:id',
      redirect: (_, state) =>
          helpCategory(state.pathParameters['id'] ?? '') == null
          ? '/help'
          : null,
      builder: (_, state) => HelpCategoryScreen(
        category: helpCategory(state.pathParameters['id']!)!,
      ),
    ),
    GoRoute(
      path: 'article/:id',
      redirect: (_, state) =>
          helpArticle(state.pathParameters['id'] ?? '') == null
          ? '/help'
          : null,
      builder: (_, state) =>
          HelpArticleScreen(article: helpArticle(state.pathParameters['id']!)!),
    ),
  ],
);

/// Offline Help Center hub.
class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key});

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setQuery(String value) => setState(() => _query = value.trim());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final searching = _query.isNotEmpty;
    final results = searching ? searchHelp(_query) : const <HelpArticle>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Help Center')),
      body: ContentWidth(
        child: ListView(
          key: const ValueKey('help-hub'),
          padding: EdgeInsets.fromLTRB(
            ScanDesign.gutter,
            8,
            ScanDesign.gutter,
            ScanDesign.gutter + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Text('How can we help?', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Short guides for scanning, editing and sharing. '
              'Everything works offline.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('help-search'),
              controller: _search,
              onChanged: _setQuery,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search guides',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                suffixIcon: searching
                    ? IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _search.clear();
                          _setQuery('');
                        },
                      )
                    : null,
              ),
            ),
            if (searching)
              ..._searchResults(context, results)
            else ...[
              const SizedBox(height: 20),
              const _QuickStartCard(),
              const SizedBox(height: 24),
              Text('Browse topics', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              const _TopicGrid(),
              const SizedBox(height: 24),
              Text('Troubleshooting', style: theme.textTheme.titleMedium),
              for (final article in helpArticlesIn(troubleshootingId))
                _ArticleTile(article: article, showSummary: false),
              const SizedBox(height: 24),
              Text('Privacy & offline', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              const _PrivacyCard(),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _searchResults(BuildContext context, List<HelpArticle> found) {
    if (found.isEmpty) {
      return [
        Semantics(
          liveRegion: true,
          child: const Notice(
            Icons.search_off,
            'No guides found',
            'Try another word, such as crop, PDF or Nepali.',
          ),
        ),
      ];
    }
    return [
      const SizedBox(height: 12),
      Semantics(
        liveRegion: true,
        child: Text(
          found.length == 1 ? '1 guide' : '${found.length} guides',
          style: Theme.of(context).textTheme.labelLarge,
        ),
      ),
      for (final article in found)
        _ArticleTile(article: article, subtitle: article.category.title),
    ];
  }
}

/// Lists the guides in one category.
class HelpCategoryScreen extends StatelessWidget {
  const HelpCategoryScreen({required this.category, super.key});
  final HelpCategory category;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          category.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: ContentWidth(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            ScanDesign.gutter,
            8,
            ScanDesign.gutter,
            ScanDesign.gutter + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Text(
              category.summary,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            for (final article in helpArticlesIn(category.id))
              _ArticleTile(article: article),
          ],
        ),
      ),
    );
  }
}

/// One guide: summary, numbered steps, a tip and an optional limitation.
class HelpArticleScreen extends StatelessWidget {
  const HelpArticleScreen({required this.article, super.key});
  final HelpArticle article;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final next = nextHelpArticle(article);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          article.category.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: ContentWidth(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            ScanDesign.gutter,
            8,
            ScanDesign.gutter,
            ScanDesign.gutter + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Semantics(
              header: true,
              child: Text(article.title, style: theme.textTheme.headlineSmall),
            ),
            const SizedBox(height: 6),
            Text(
              article.summary,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            for (final (index, step) in article.steps.indexed)
              _Step(number: index + 1, text: step),
            const SizedBox(height: 6),
            _Callout(
              icon: Icons.lightbulb_outline,
              title: 'Tip',
              text: article.tip,
            ),
            if (article.limitation case final limitation?) ...[
              const SizedBox(height: 12),
              _Callout(
                icon: Icons.info_outline,
                title: 'Good to know',
                text: limitation,
              ),
            ],
            if (next != null) ...[
              const SizedBox(height: 24),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => context.push(helpArticlePath(next.id)),
                  icon: const Icon(Icons.arrow_forward),
                  label: Text('Next: ${next.title}'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

BoxDecoration _panel(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return BoxDecoration(
    color: colors.surfaceContainerLow,
    borderRadius: BorderRadius.circular(ScanDesign.radius),
    border: Border.all(color: colors.outlineVariant),
  );
}

class _QuickStartCard extends StatelessWidget {
  const _QuickStartCard();

  static const _steps = [
    (Icons.document_scanner_outlined, 'Scan'),
    (Icons.crop, 'Crop'),
    (Icons.tune, 'Edit'),
    (Icons.picture_as_pdf_outlined, 'Export'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget step((IconData, String) item) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: colors.outline),
          ),
          child: Icon(item.$1, size: 20),
        ),
        const SizedBox(height: 6),
        Text(
          item.$2,
          style: theme.textTheme.labelMedium,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
    void open() => context.push(helpArticlePath(quickStartArticleId));
    return Semantics(
      button: true,
      label: 'Quick start: scan, crop, edit and export a document',
      onTap: open,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: Ink(
          decoration: _panel(context),
          child: InkWell(
            key: const ValueKey('help-quick-start'),
            borderRadius: BorderRadius.circular(ScanDesign.radius),
            onTap: open,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Quick start',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final compact =
                          constraints.maxWidth < 300 ||
                          MediaQuery.textScalerOf(context).scale(14) > 14 * 1.3;
                      if (compact) {
                        return Wrap(
                          alignment: WrapAlignment.spaceAround,
                          runSpacing: 12,
                          children: [
                            for (final item in _steps)
                              SizedBox(
                                width: constraints.maxWidth / 2 - 1,
                                child: step(item),
                              ),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          for (final (index, item) in _steps.indexed) ...[
                            if (index > 0)
                              Icon(
                                Icons.chevron_right,
                                size: 16,
                                color: colors.onSurfaceVariant,
                              ),
                            Expanded(child: step(item)),
                          ],
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopicGrid extends StatelessWidget {
  const _TopicGrid();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final width = (constraints.maxWidth - gap) / 2;
        return Wrap(
          key: const ValueKey('help-topics'),
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final category in helpTopicCategories)
              SizedBox(
                width: width,
                child: Semantics(
                  button: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Ink(
                      decoration: _panel(context),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(ScanDesign.radius),
                        onTap: () => context.push(helpTopicPath(category.id)),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 88),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(category.icon, size: 24),
                                const SizedBox(height: 10),
                                Text(
                                  category.title,
                                  style: theme.textTheme.titleSmall,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${helpArticlesIn(category.id).length} guides',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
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

class _PrivacyCard extends StatelessWidget {
  const _PrivacyCard();

  static const _rows = [
    (
      Icons.wifi_off,
      'ScanFlow works without an internet connection. '
          'It has no account and no cloud upload.',
    ),
    (
      Icons.phone_android,
      'Scanning, text recognition, QR decoding and background removal '
          'run on your device.',
    ),
    (
      Icons.folder_outlined,
      'Documents are stored privately inside the app. Uninstalling ScanFlow '
          'removes them, so use Save a copy for files you want to keep.',
    ),
    (
      Icons.history_toggle_off,
      'QR results are not stored. Shared files go only where you '
          'choose to send them.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('help-privacy'),
    decoration: _panel(context),
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
    child: Column(
      children: [
        for (final (icon, text) in _rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20),
                const SizedBox(width: 12),
                Expanded(child: Text(text)),
              ],
            ),
          ),
      ],
    ),
  );
}

class _ArticleTile extends StatelessWidget {
  const _ArticleTile({
    required this.article,
    this.subtitle,
    this.showSummary = true,
  });
  final HelpArticle article;
  final String? subtitle;
  final bool showSummary;

  @override
  Widget build(BuildContext context) {
    final text = subtitle ?? (showSummary ? article.summary : null);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(article.icon),
      title: Text(article.title),
      subtitle: text == null
          ? null
          : Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(helpArticlePath(article.id)),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text});
  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Semantics(
        label: 'Step $number. $text',
        excludeSemantics: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: theme.colorScheme.outline),
              ),
              child: Text('$number', style: theme.textTheme.labelLarge),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(text, style: theme.textTheme.bodyLarge),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Callout extends StatelessWidget {
  const _Callout({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: _panel(context),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.labelLarge),
                const SizedBox(height: 2),
                Text(text),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
