import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';

/// Puts every card away, or brings them back. It is drawn as what it does: the
/// two cards on it go down into the pocket when the real ones do.
class TuckButton extends StatelessWidget {
  const TuckButton({super.key, required this.tucked, required this.onPressed});

  final bool tucked;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: tucked ? 'Show cards' : 'Hide cards',
    icon: TweenAnimationBuilder(
      tween: Tween<double>(end: tucked ? 1 : 0),
      duration: Motion.of(context, Motion.slow),
      curve: Motion.curve,
      builder: (_, t, _) => CustomPaint(
        size: const Size.square(23),
        painter: _TuckGlyph(t, SpendWiseColors.dim),
      ),
    ),
  );
}

class _TuckGlyph extends CustomPainter with GroundAware {
  _TuckGlyph(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // The pocket is taller for having nothing standing in it.
    final lip = 13 - 3.5 * t;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, 0, 24, lip));
    for (final (i, top) in const [4.0, 8.4].indexed) {
      final gone = ((t * 1.35) - (1 - i) * .35).clamp(0.0, 1.0);
      final y = top + (lip + 2 - top) * gone;
      final inset = 1.4 * (1 - i);
      canvas.drawRRect(
        RRect.fromLTRBR(5 + inset, y, 19 - inset, 22, const Radius.circular(2)),
        line,
      );
    }
    canvas
      ..restore()
      ..drawRRect(
        RRect.fromLTRBR(3.2, lip, 20.8, 20.4, const Radius.circular(3)),
        line,
      )
      ..drawLine(
        Offset(12 - 2.4 * math.max(.4, t), lip + 4.2),
        Offset(12 + 2.4 * math.max(.4, t), lip + 4.2),
        line,
      );
  }

  @override
  bool shouldRepaint(_TuckGlyph old) =>
      groundMoved(old) || old.t != t || old.color != color;
}
