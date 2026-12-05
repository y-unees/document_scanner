import 'package:flutter/material.dart';

class DocumentViewport extends StatefulWidget {
  const DocumentViewport({
    required this.child,
    required this.onStep,
    super.key,
  });

  final Widget child;
  final ValueChanged<int> onStep;

  @override
  State<DocumentViewport> createState() => _DocumentViewportState();
}

class _DocumentViewportState extends State<DocumentViewport>
    with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  final _pointers = <int>{};
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 175),
  );
  Matrix4Tween? _tween;
  Offset _tap = Offset.zero;
  Offset _start = Offset.zero;
  var _canSwipe = false;

  double get _scale => _transform.value.getMaxScaleOnAxis();

  @override
  void initState() {
    super.initState();
    _animation.addListener(_animateZoom);
  }

  void _animateZoom() {
    _transform.value = _tween!.transform(
      Curves.easeOutCubic.transform(_animation.value),
    );
  }

  void _doubleTap(Size size) {
    final next = Matrix4.identity();
    if (_scale <= 1.015) {
      const scale = 2.5;
      final x = (_tap.dx * (1 - scale)).clamp(size.width * (1 - scale), 0.0);
      final y = (_tap.dy * (1 - scale)).clamp(size.height * (1 - scale), 0.0);
      next.translateByDouble(x, y, 0, 1);
      next.scaleByDouble(scale, scale, 1, 1);
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _transform.value = next;
    } else {
      _tween = Matrix4Tween(begin: _transform.value.clone(), end: next);
      _animation.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (_animation.isAnimating) _animation.stop();
        _canSwipe = _pointers.isEmpty && _scale <= 1.015;
        if (_canSwipe) _start = event.position;
        _pointers.add(event.pointer);
      },
      onPointerMove: (event) {
        if (!_canSwipe) return;
        final drag = event.position - _start;
        if (drag.dy.abs() > 24 && drag.dy.abs() > drag.dx.abs() * 1.2) {
          _canSwipe = false;
        }
      },
      onPointerUp: (event) {
        final tracked = _pointers.remove(event.pointer);
        final drag = event.position - _start;
        if (tracked &&
            _canSwipe &&
            _scale <= 1.015 &&
            drag.dx.abs() >= 48 &&
            drag.dx.abs() >= drag.dy.abs() * 1.45) {
          widget.onStep(drag.dx < 0 ? 1 : -1);
        }
        _canSwipe = false;
      },
      onPointerCancel: (event) {
        _pointers.remove(event.pointer);
        _canSwipe = false;
      },
      child: GestureDetector(
        onDoubleTapDown: (details) => _tap = details.localPosition,
        onDoubleTap: () => _doubleTap(constraints.biggest),
        child: InteractiveViewer(
          transformationController: _transform,
          minScale: 1,
          maxScale: 5,
          onInteractionUpdate: (details) {
            if (details.pointerCount > 1 || _scale > 1.015) _canSwipe = false;
          },
          child: widget.child,
        ),
      ),
    ),
  );

  @override
  void dispose() {
    _animation.dispose();
    _transform.dispose();
    super.dispose();
  }
}
