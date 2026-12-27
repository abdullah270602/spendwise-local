import 'package:flutter/material.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';

/// Pushes the cards down into the wallet, or draws them up. It is drawn as what
/// it does: the cards on it go down when the real ones do.
class TuckButton extends StatelessWidget {
  const TuckButton({super.key, required this.tucked, required this.onPressed});

  final bool tucked;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: tucked ? 'Spread cards' : 'Tuck cards in',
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
    const lip = 13.0;
    canvas
      ..save()
      ..clipRect(const Rect.fromLTRB(0, 0, 24, lip));
    for (final (i, top) in const [3.6, 8.2].indexed) {
      final inset = 1.4 * (1 - i) * (1 - t);
      canvas.drawRRect(
        RRect.fromLTRBR(
          5 + inset,
          top + (9.4 - top) * t,
          19 - inset,
          22,
          const Radius.circular(2),
        ),
        line,
      );
    }
    canvas
      ..restore()
      ..drawRRect(
        RRect.fromLTRBR(3.2, lip, 20.8, 20.4, const Radius.circular(3)),
        line,
      );
  }

  @override
  bool shouldRepaint(_TuckGlyph old) =>
      groundMoved(old) || old.t != t || old.color != color;
}
