import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scanflow/features/document_library/library_store.dart';
import 'package:scanflow/core/design.dart';
import 'package:scanflow/features/settings/preferences.dart';
import 'package:scanflow/main.dart';

class _EmptyLibrary extends LibraryController {
  @override
  Future<List<LibraryItem>> build() async => [];
}

class _TestPreferences extends PreferencesController {
  @override
  Future<Preferences> build() async => const Preferences(theme: ThemeMode.dark);
}

void main() {
  test('light and dark palettes use monochrome roles', () {
    final light = ScanDesign.theme(Brightness.light).colorScheme;
    final dark = ScanDesign.theme(Brightness.dark).colorScheme;
    expect(light.surface, const Color(0xffffffff));
    expect(light.primary, const Color(0xff0a0a0a));
    expect(light.surfaceContainer, const Color(0xfff5f5f5));
    expect(dark.surface, const Color(0xff0a0a0a));
    expect(dark.primary, const Color(0xffffffff));
    expect(dark.surfaceContainer, const Color(0xff171717));
    for (final scheme in [light, dark]) {
      for (final color in [
        scheme.primary,
        scheme.secondary,
        scheme.tertiary,
        scheme.error,
        scheme.surface,
        scheme.onSurfaceVariant,
      ]) {
        expect(color.r, color.g);
        expect(color.g, color.b);
      }
    }
  });
  testWidgets('home actions, empty library, navigation, and dark theme', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryProvider.overrideWith(_EmptyLibrary.new),
          preferencesProvider.overrideWith(_TestPreferences.new),
        ],
        child: const ScanFlow(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ScanFlow)),
    );
    expect(
      (await container.read(preferencesProvider.future)).theme,
      ThemeMode.dark,
    );
    await tester.pumpAndSettle();
    expect(find.text('Scan Document'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Scan Document')).style?.color,
      const Color(0xff0a0a0a),
    );
    expect(find.text('Import Images'), findsOneWidget);
    expect(find.text('Enhance Photo'), findsOneWidget);
    expect(find.text('No documents yet'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.text('Recent documents'))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.text('Documents'));
    await tester.pumpAndSettle();
    expect(find.text('Your library is empty'), findsOneWidget);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Document filter'), findsOneWidget);
  });
}
