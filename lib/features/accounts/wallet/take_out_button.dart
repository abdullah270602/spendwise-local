import 'package:flutter/material.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';

/// Takes every card out of the wallet and lays it down whole, or puts them all
/// back. It is a picture of what it would do.
class TakeOutButton extends StatelessWidget {
  const TakeOutButton({
    super.key,
    required this.out,
    required this.cards,
    required this.onPressed,
  });

  /// They are out already.
  final bool out;

  /// How many there are to take.
  final int cards;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: switch ((out, cards)) {
      (false, 1) => 'Take card out',
      (true, 1) => 'Put card back',
      (false, _) => 'Take cards out',
      (true, _) => 'Put cards back',
    },
    icon: TweenAnimationBuilder(
      tween: Tween<double>(end: out ? 1 : 0),
      duration: Motion.of(context, Motion.slow),
      curve: Motion.curve,
      builder: (_, t, _) => CustomPaint(
        size: const Size.square(23),
        painter: _Glyph(t, SpendWiseColors.dim),
      ),
    ),
  );
}

/// Two cards one above the other, which become a card standing in a wallet.
class _Glyph extends CustomPainter with GroundAware {
  _Glyph(this.t, this.color);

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
    final lip = 13.4 - .8 * t;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, 0, 24, lip - 1 + 12 * (1 - t)))
      ..drawRRect(
        RRect.fromLTRBR(
          4 + 1.6 * t,
          3.6 + 2.6 * t,
          20 - 1.6 * t,
          10.6 + 6 * t,
          const Radius.circular(2.2),
        ),
        line,
      )
      ..restore();
    // The lower card's top edge dips, and it is the front of a wallet.
    final dip = 2.6 * t;
    canvas.drawPath(
      Path()
        ..moveTo(6.2, lip)
        ..lineTo(8.6, lip)
        ..cubicTo(10.2, lip, 10.4, lip + dip, 12, lip + dip)
        ..cubicTo(13.6, lip + dip, 13.8, lip, 15.4, lip)
        ..lineTo(17.8, lip)
        ..arcToPoint(Offset(20, lip + 2.2), radius: const Radius.circular(2.2))
        ..lineTo(20, 18.2)
        ..arcToPoint(
          const Offset(17.8, 20.4),
          radius: const Radius.circular(2.2),
        )
        ..lineTo(6.2, 20.4)
        ..arcToPoint(const Offset(4, 18.2), radius: const Radius.circular(2.2))
        ..lineTo(4, lip + 2.2)
        ..arcToPoint(Offset(6.2, lip), radius: const Radius.circular(2.2))
        ..close(),
      line,
    );
  }

  @override
  bool shouldRepaint(_Glyph old) =>
      groundMoved(old) || old.t != t || old.color != color;
}
