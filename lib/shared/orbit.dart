import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app/theme.dart';

class OrbitArtwork extends StatelessWidget {
  const OrbitArtwork({
    this.child,
    this.phase = 1,
    this.alignment = Alignment.center,
    super.key,
  });
  final Widget? child;
  final double phase;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Rings(Theme.of(context).colorScheme.primary, phase, alignment),
    child: child,
  );
}

class _Rings extends CustomPainter {
  _Rings(this.color, this.phase, this.alignment);
  final Color color;
  final double phase;
  final Alignment alignment;

  @override
  void paint(Canvas canvas, Size size) {
    final center = alignment.alongSize(size);
    final radius = math.min(size.width, size.height);
    for (var i = 0; i < 4; i++) {
      final visible = (phase * 1.6 - i * .14).clamp(0.0, 1.0);
      canvas.drawCircle(
        center,
        radius * (.21 + i * .088) * (.85 + .15 * visible),
        Paint()
          ..color = color.withValues(alpha: (.35 - i * .061) * visible)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_Rings old) =>
      color != old.color || phase != old.phase || alignment != old.alignment;
}

class ZoomMonogram extends StatelessWidget {
  const ZoomMonogram({this.size = 84, super.key});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Workspace monogram',
    image: true,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: zoomViolet,
        borderRadius: BorderRadius.circular(size / 3),
      ),
      alignment: Alignment.center,
      child: Text(
        'Z',
        style: TextStyle(
          fontFamily: zoomHeading,
          fontSize: size * .48,
          fontWeight: FontWeight.w700,
          color: zoomInk,
        ),
      ),
    ),
  );
}
