import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:scanflow/core/design.dart';
import 'package:scanflow/features/help/help_content.dart';
import 'package:scanflow/features/help/help_screen.dart';

Future<GoRouter> _pumpHelp(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  Size size = const Size(360, 640),
  double textScale = 1,
  String initial = '/help',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(path: '/', builder: (_, _) => const Text('home')),
      helpRoute,
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      theme: ScanDesign.theme(brightness),
      routerConfig: router,
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

final _scroller = find.byType(Scrollable).first;

String _allText(HelpArticle article) => [
  article.title,
  article.summary,
  ...article.steps,
  article.tip,
  ?article.limitation,
].join(' ');

void main() {
  group('Help content', () {
    test('every article belongs to a known category with useful content', () {
      final ids = <String>{};
      for (final article in helpArticles) {
        expect(ids.add(article.id), isTrue, reason: 'duplicate ${article.id}');
        expect(helpCategory(article.categoryId), isNotNull);
        expect(article.steps, isNotEmpty);
        expect(article.steps.length, lessThanOrEqualTo(4));
        expect(article.tip, isNotEmpty);
      }
      for (final category in helpCategories) {
        expect(helpArticlesIn(category.id), isNotEmpty, reason: category.id);
      }
      expect(helpArticle(quickStartArticleId), isNotNull);
      expect(helpTopicCategories.map((c) => c.title), [
        'Scan & Import',
        'Edit Documents',
        'Save & Share',
        'Extract Text',
        'QR Scanner',
        'Remove BG',
      ]);
    });

    test('no guide describes removed features', () {
      for (final article in helpArticles) {
        final text = _allText(article).toLowerCase();
        expect(text, isNot(contains('image tools')), reason: article.id);
        expect(text, isNot(contains('protect pdf')), reason: article.id);
        expect(
          text,
          isNot(contains('password protection')),
          reason: article.id,
        );
        expect(text, isNot(contains('aes')), reason: article.id);
      }
    });

    test('slow preview advice no longer blames PDF quality', () {
      final slow = helpArticle('t-slow')!;
      expect(slow.steps.join(' '), contains('not on the PDF quality setting'));
    });

    test('Nepali support and its searchable PDF limit are explained', () {
      expect(helpArticle('ocr')!.steps.join(' '), contains('Nepali'));
      expect(helpArticle('ocr')!.steps.join(' '), contains('UTF-8'));
      expect(
        helpArticle('searchable-pdf')!.limitation,
        contains('Nepali searchable PDFs are not supported'),
      );
    });

    test('search matches titles, categories, descriptions and keywords', () {
      List<String> ids(String query) =>
          searchHelp(query).map((a) => a.id).toList();
      expect(ids('nepali'), containsAll(['ocr', 'searchable-pdf']));
      expect(ids('PASSWORD'), contains('protected-pdf'));
      expect(ids('encrypted'), ['protected-pdf']);
      expect(ids('remove bg'), containsAll(['bg-remove', 'bg-refine']));
      expect(
        ids('scan & import'),
        containsAll(['first-scan', 'multi-page', 'import', 'crop']),
      );
      expect(ids('wifi'), contains('qr-wifi'));
      expect(ids('transparent'), contains('bg-remove'));
      expect(ids('  crop   corners '), contains('crop'));
      expect(ids('xylophone'), isEmpty);
      expect(searchHelp('   ').length, helpArticles.length);
    });
  });

  group('Help Center screens', () {
    for (final brightness in Brightness.values) {
      testWidgets('hub shows every section in ${brightness.name} theme', (
        tester,
      ) async {
        await _pumpHelp(tester, brightness: brightness);
        expect(find.text('Help Center'), findsOneWidget);
        expect(find.text('How can we help?'), findsOneWidget);
        expect(find.byKey(const ValueKey('help-search')), findsOneWidget);
        expect(find.byKey(const ValueKey('help-quick-start')), findsOneWidget);
        for (final category in helpTopicCategories) {
          expect(find.text(category.title), findsOneWidget);
        }
        await tester.scrollUntilVisible(
          find.text('Troubleshooting'),
          200,
          scrollable: _scroller,
        );
        expect(find.text('The camera doesn’t open'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('help-privacy')),
          200,
          scrollable: _scroller,
        );
        expect(find.text('Privacy & offline'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('large text on a narrow screen does not overflow', (
      tester,
    ) async {
      await _pumpHelp(tester, size: const Size(320, 640), textScale: 2);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('help-privacy')),
        300,
        scrollable: _scroller,
      );
      expect(tester.takeException(), isNull);
      await _pumpHelp(
        tester,
        size: const Size(320, 640),
        textScale: 2,
        initial: '/help/article/protected-pdf',
      );
      await tester.scrollUntilVisible(
        find.text('Good to know'),
        300,
        scrollable: _scroller,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('topic, article, next guide and back navigation', (
      tester,
    ) async {
      await _pumpHelp(tester);
      await tester.ensureVisible(find.text('Save & Share'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save & Share'));
      await tester.pumpAndSettle();
      expect(find.text('Export PDFs and manage your files.'), findsOneWidget);

      await tester.tap(find.text('Open a password-protected PDF'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Save a copy'), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('Good to know'),
        200,
        scrollable: _scroller,
      );

      await tester.scrollUntilVisible(
        find.textContaining('Next: '),
        200,
        scrollable: _scroller,
      );
      await tester.tap(find.textContaining('Next: '));
      await tester.pumpAndSettle();
      expect(find.text('Continue an unfinished scan'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Next: Continue an unfinished scan'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Export PDFs and manage your files.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Help Center'), findsOneWidget);
    });

    testWidgets('quick start opens the first scan guide', (tester) async {
      await _pumpHelp(tester);
      await tester.tap(find.byKey(const ValueKey('help-quick-start')));
      await tester.pumpAndSettle();
      expect(find.text('Scan your first document'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^Step 1\. ')), findsOneWidget);
    });

    testWidgets('search shows results, empty state and clears', (tester) async {
      await _pumpHelp(tester);
      final field = find.byKey(const ValueKey('help-search'));
      await tester.enterText(field, 'nepali');
      await tester.pumpAndSettle();
      expect(find.text('Extract English or Nepali text'), findsOneWidget);
      expect(find.text('Make a searchable PDF'), findsOneWidget);
      expect(find.byKey(const ValueKey('help-quick-start')), findsNothing);

      await tester.enterText(field, 'xylophone');
      await tester.pumpAndSettle();
      expect(find.text('No guides found'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('help-quick-start')), findsOneWidget);
    });

    testWidgets('unknown topics and articles return to the hub', (
      tester,
    ) async {
      final router = await _pumpHelp(tester, initial: '/help/article/nope');
      expect(find.text('How can we help?'), findsOneWidget);
      router.go('/help/topic/nope');
      await tester.pumpAndSettle();
      expect(find.text('How can we help?'), findsOneWidget);
    });
  });
}
