import 'package:flutter/material.dart';

enum BackgroundTool {
  move('Move', Icons.pan_tool_outlined),
  remove('Remove', Icons.auto_fix_off_outlined),
  restore('Restore', Icons.brush_outlined),
  refine('Refine', Icons.tune),
  backdrop('Backdrop', Icons.layers_outlined);

  const BackgroundTool(this.label, this.icon);
  final String label;
  final IconData icon;

  bool get isBrush => this == remove || this == restore;
}

enum BackdropOption {
  transparent('Transparent', Icons.grid_on),
  solid('Solid color', Icons.palette_outlined),
  image('Custom image', Icons.image_outlined),
  blur('Blur original background', Icons.blur_on);

  const BackdropOption(this.label, this.icon);
  final String label;
  final IconData icon;
}

class BackgroundToolbar extends StatelessWidget {
  const BackgroundToolbar({
    super.key,
    required this.tool,
    required this.brush,
    required this.feather,
    required this.backdrop,
    required this.onTool,
    required this.onBrush,
    required this.onFeather,
    required this.onBackdrop,
  });

  final BackgroundTool tool;
  final double brush;
  final int feather;
  final BackdropOption backdrop;
  final ValueChanged<BackgroundTool>? onTool;
  final ValueChanged<double>? onBrush;
  final ValueChanged<int>? onFeather;
  final ValueChanged<BackdropOption>? onBackdrop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            for (final entry in BackgroundTool.values)
              IconButton(
                tooltip: entry.label,
                isSelected: entry == tool,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(48),
                  backgroundColor: entry == tool
                      ? theme.colorScheme.primary
                      : null,
                  foregroundColor: entry == tool
                      ? theme.colorScheme.onPrimary
                      : null,
                ),
                onPressed: onTool == null ? null : () => onTool!(entry),
                icon: Icon(entry.icon, size: 22),
              ),
          ],
        ),
        if (tool.isBrush)
          Row(
            children: [
              const Text('Brush size'),
              Expanded(
                child: Semantics(
                  label: 'Brush size',
                  child: Slider(
                    min: .012,
                    max: .18,
                    value: brush,
                    onChanged: onBrush,
                  ),
                ),
              ),
            ],
          ),
        if (tool == BackgroundTool.refine)
          Row(
            children: [
              const Expanded(child: Text('Edge feathering')),
              DropdownButton<int>(
                value: feather,
                onChanged: onFeather == null
                    ? null
                    : (value) {
                        if (value != null) onFeather!(value);
                      },
                items: [
                  for (final (value, label) in [
                    (0, 'Off'),
                    (1, 'Low'),
                    (2, 'Medium'),
                    (4, 'High'),
                  ])
                    DropdownMenuItem(value: value, child: Text(label)),
                ],
              ),
            ],
          ),
        if (tool == BackgroundTool.backdrop)
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final entry in BackdropOption.values)
                IconButton(
                  tooltip: entry.label,
                  isSelected: backdrop == entry,
                  selectedIcon: Icon(entry.icon, fill: 1),
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(48),
                    backgroundColor: backdrop == entry
                        ? theme.colorScheme.surfaceContainerHighest
                        : null,
                  ),
                  onPressed: onBackdrop == null
                      ? null
                      : () => onBackdrop!(entry),
                  icon: Icon(entry.icon),
                ),
            ],
          ),
      ],
    );
  }
}
