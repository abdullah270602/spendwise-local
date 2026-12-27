import 'package:flutter/material.dart';

import '../app/money_words.dart';
import '../app/motion.dart';
import '../app/theme.dart';
import '../features/shell/spendwise_view_model.dart';

/// How large the code beside a figure of [size] is, and the space between
/// them. Set by eye for each of the sizes the app draws money in.
(double, double) _codeBeside(double size) => switch (size) {
  >= 50 => (20, 7),
  >= 30 => (17, 5.5),
  >= 18 => (14, 4),
  >= 15 => (13, 4),
  _ => (size * .86, size * .25),
};

/// How wide the font's own space is, against its size.
const _space = .224;

/// [figure] with its code, where it has one, small and quiet in front of the
/// number: "−USD 20". For a line that is a figure; inside a sentence money is
/// plain text.
TextSpan figureSpan(
  String figure, {
  required TextStyle style,
  Color? codeColor,
}) {
  final parts = RegExp(r'^([−+]?)([A-Z]{3})\u00A0(.*)$').firstMatch(figure);
  if (parts == null) return TextSpan(text: figure, style: style);
  final (size, gap) = _codeBeside(style.fontSize!);
  final code = TextStyle(
    fontFamily: SpendWiseType.sans,
    fontSize: size,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
    color: codeColor ?? SpendWiseColors.dim,
  );
  return TextSpan(
    style: style,
    children: [
      if (parts[1]!.isNotEmpty) TextSpan(text: parts[1]),
      TextSpan(text: parts[2], style: code),
      TextSpan(
        text: '\u00A0',
        // Only its width is wanted, never a taller line.
        style: code.copyWith(fontSize: gap / _space, height: .5),
      ),
      TextSpan(text: parts[3]),
    ],
  );
}

/// [money] drawn the same way, its currency always named.
TextSpan moneySpan(
  MoneyViewData money, {
  required TextStyle style,
  bool signed = false,
  bool cents = true,
  Color? codeColor,
}) => figureSpan(
  formatMoney(money, signed: signed, cents: cents),
  style: style,
  codeColor: codeColor,
);

/// A figure that names its currency, at whatever size [style] is.
///
/// It shrinks to its room and is never cut. With [travel] it goes from one
/// amount to the next; from one currency to another it only changes, because
/// no amount of one is on the way to an amount of the other.
class MoneyFigure extends StatelessWidget {
  const MoneyFigure(
    this.money, {
    super.key,
    required this.style,
    this.signed = false,
    this.cents = true,
    this.codeColor,
    this.travel = Duration.zero,
    this.alignment = Alignment.centerLeft,
  });

  final MoneyViewData money;
  final TextStyle style;
  final bool signed;
  final bool cents;

  /// Quiet, unless it is drawn on something with an ink of its own.
  final Color? codeColor;
  final Duration travel;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: alignment,
    child: TweenAnimationBuilder<int>(
      key: ValueKey(money.currency),
      tween: IntTween(end: money.minorUnits),
      duration: Motion.of(context, travel),
      curve: Motion.curve,
      builder: (context, minor, _) => Text.rich(
        moneySpan(
          MoneyViewData(minor, currency: money.currency),
          style: style,
          signed: signed,
          cents: cents,
          codeColor: codeColor,
        ),
        maxLines: 1,
        softWrap: false,
        semanticsLabel: spoken(
          formatMoney(money, signed: signed, cents: cents),
        ),
      ),
    ),
  );
}
