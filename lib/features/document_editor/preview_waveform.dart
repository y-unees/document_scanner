import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

class PreviewWaveform extends StatefulWidget {
  const PreviewWaveform({required this.waiting, super.key});

  final bool waiting;

  @override
  State<PreviewWaveform> createState() => _PreviewWaveformState();
}

class _PreviewWaveformState extends State<PreviewWaveform>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );
  Timer? _delay;
  var _visible = false;

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(PreviewWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.waiting != widget.waiting) _update();
  }

  void _update() {
    _delay?.cancel();
    if (widget.waiting) {
      _delay = Timer(const Duration(milliseconds: 150), () {
        setState(() => _visible = true);
        _syncMotion();
      });
    } else {
      _visible = false;
      _animation.stop();
    }
  }

  void _syncMotion() {
    if (_visible && !MediaQuery.disableAnimationsOf(context)) {
      if (!_animation.isAnimating) _animation.repeat();
    } else {
      _animation.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: 'Updating preview',
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: SizedBox(
            height: 22,
            child: AnimatedBuilder(
              animation: _animation,
              builder: (_, _) => Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(4, (i) {
                  final amplitude = reduced
                      ? const [.35, .85, .65, .4][i]
                      : (1 +
                                math.sin(
                                  (_animation.value - i * .16) * 2 * math.pi,
                                )) /
                            2;
                  return Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    width: 3,
                    height: 4 + 10 * amplitude,
                    decoration: BoxDecoration(
                      color: colors.onSurface,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _delay?.cancel();
    _animation.dispose();
    super.dispose();
  }
}
