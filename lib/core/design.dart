import 'package:flutter/material.dart';

import 'models.dart';

abstract final class ScanDesign {
  static const gutter = 24.0;
  static const radius = 12.0;

  static ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final background = Color(dark ? 0xff0a0a0a : 0xffffffff);
    final surface = Color(dark ? 0xff171717 : 0xfff5f5f5);
    final elevated = Color(dark ? 0xff202020 : 0xfffafafa);
    final foreground = Color(dark ? 0xffffffff : 0xff0a0a0a);
    final secondary = Color(dark ? 0xffa3a3a3 : 0xff737373);
    final border = Color(dark ? 0xff292929 : 0xffe5e5e5);
    final colors =
        ColorScheme.fromSeed(
          seedColor: foreground,
          brightness: brightness,
          dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
        ).copyWith(
          surface: background,
          surfaceDim: surface,
          surfaceBright: elevated,
          surfaceContainerLowest: background,
          surfaceContainerLow: elevated,
          surfaceContainer: surface,
          surfaceContainerHigh: elevated,
          surfaceContainerHighest: border,
          surfaceTint: Colors.transparent,
          primary: foreground,
          onPrimary: background,
          primaryContainer: surface,
          onPrimaryContainer: foreground,
          secondary: foreground,
          onSecondary: background,
          secondaryContainer: border,
          onSecondaryContainer: foreground,
          onSurface: foreground,
          onSurfaceVariant: secondary,
          outline: secondary,
          outlineVariant: border,
          inverseSurface: foreground,
          onInverseSurface: background,
          inversePrimary: background,
          error: foreground,
          onError: background,
          errorContainer: border,
          onErrorContainer: foreground,
        );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    final field = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: border),
    );
    final base = ThemeData(
      colorScheme: colors,
      scaffoldBackgroundColor: background,
    );
    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        headlineLarge: const TextStyle(
          fontSize: 36,
          fontWeight: FontWeight.w700,
          letterSpacing: -1.7,
          height: 1.04,
        ),
        titleLarge: const TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w700,
          letterSpacing: -.55,
        ),
        titleMedium: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -.2,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: foreground,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: gutter,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: background,
        indicatorColor: surface,
        height: 64,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: shape,
          minimumSize: const Size(48, 48),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: shape,
          side: BorderSide(color: border),
          minimumSize: const Size(48, 48),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          shape: shape,
          side: BorderSide(color: border),
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          selectedBackgroundColor: foreground,
          selectedForegroundColor: background,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: elevated,
        border: field,
        enabledBorder: field,
        focusedBorder: field.copyWith(
          borderSide: BorderSide(color: foreground),
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: elevated,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: elevated,
        elevation: 2,
        shape: shape,
      ),
    );
  }
}

class OptionBar<T> extends StatelessWidget {
  const OptionBar({
    required this.values,
    required this.selected,
    required this.label,
    required this.onChanged,
    super.key,
  });
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: SegmentedButton<T>(
      showSelectedIcon: false,
      segments: [
        for (final value in values)
          ButtonSegment(
            value: value,
            label: Text(label(value), textAlign: TextAlign.center),
          ),
      ],
      selected: {selected},
      onSelectionChanged: onChanged == null
          ? null
          : (value) => onChanged!(value.single),
    ),
  );
}

class FieldSection extends StatelessWidget {
  const FieldSection(this.label, {required this.child, super.key});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

class PaperPicker extends StatelessWidget {
  const PaperPicker({
    required this.selected,
    required this.onChanged,
    super.key,
  });
  final Paper selected;
  final ValueChanged<Paper>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final paper in Paper.values)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                right: paper == Paper.values.last ? 0 : 8,
              ),
              child: Semantics(
                selected: selected == paper,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 10,
                    ),
                    backgroundColor: selected == paper
                        ? colors.surfaceContainerHighest
                        : colors.surfaceBright,
                    side: BorderSide(
                      color: selected == paper
                          ? colors.primary
                          : colors.outlineVariant,
                    ),
                  ),
                  onPressed: onChanged == null ? null : () => onChanged!(paper),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 40,
                        child: Center(
                          child: paper == Paper.original
                              ? const Icon(
                                  Icons.crop_original_outlined,
                                  size: 26,
                                )
                              : Container(
                                  width: paper == Paper.a4 ? 24 : 27,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: colors.onSurfaceVariant,
                                    ),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                        ),
                      ),
                      Text(
                        paper == Paper.original ? 'Original' : paper.label,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
