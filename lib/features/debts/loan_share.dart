import 'package:flutter/material.dart';

import '../../app/currencies.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../shell/spendwise_view_model.dart';

/// The colour a debt kind is drawn in, wherever one is drawn.
///
/// Held money is given no hue: keep and spend both mean the money is the
/// owner's, and this is the one kind that never was.
Color toneForDebtKind(DebtKind kind) => switch (kind) {
  DebtKind.lent => SpendWiseColors.keep,
  DebtKind.borrowed => SpendWiseColors.spend,
  DebtKind.holding => SpendWiseColors.dim,
};

/// What is left on a debt, in the words for the side the owner stands on.
String openWord(DebtKind kind) => switch (kind) {
  DebtKind.lent => 'still out',
  DebtKind.borrowed => 'still owed',
  DebtKind.holding => 'still held',
};

String backWord(DebtKind kind) => switch (kind) {
  DebtKind.lent => 'back',
  DebtKind.borrowed => 'paid back',
  DebtKind.holding => 'passed on',
};

/// What a running total would come to once something joins it.
String totalWords(
  SpendWiseViewModel viewModel,
  String name,
  MoneyViewData net,
) {
  final figure = viewModel.wordsFor(net.absolute);
  if (net.minorUnits == 0) return 'You and $name will be even.';
  return net.minorUnits > 0
      ? '$name will owe you $figure.'
      : 'You will owe $name $figure.';
}

/// How much of a loan is home, and the figures it is drawn from.
class LoanShare extends StatelessWidget {
  const LoanShare({super.key, required this.viewModel, required this.debt});

  final SpendWiseViewModel viewModel;
  final DebtViewData debt;

  /// The share of the bar that is filled, which is the true one except at the
  /// two ends, where a rounded pixel would be a lie. Too little to see draws
  /// nothing, rather than a sliver on a loan nobody has paid into; and short
  /// of all of it never closes the gap, so nearly settled cannot be read as
  /// settled.
  static double drawn({required int settled, required int principal}) {
    if (principal <= 0 || settled <= 0) return 0;
    if (settled >= principal) return 1;
    final share = settled / principal;
    return share < .005 ? 0 : share.clamp(0, .97);
  }

  @override
  Widget build(BuildContext context) {
    final settled = debt.settled.minorUnits;
    final home = drawn(settled: settled, principal: debt.principal.minorUnits);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: home),
            duration: Motion.of(context, Motion.slow),
            curve: Motion.curve,
            builder: (context, share, _) {
              final filled = (share * 1000).round();
              return Row(
                children: [
                  if (filled > 0)
                    Expanded(
                      flex: filled,
                      child: _segment('home', toneForDebtKind(debt.kind)),
                    ),
                  if (filled > 0 && filled < 1000) const SizedBox(width: 3),
                  if (filled < 1000)
                    Expanded(
                      flex: 1000 - filled,
                      child: _segment('out', SpendWiseColors.edge),
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Text(
          settled <= 0
              ? 'Nothing ${backWord(debt.kind)} yet, '
                    'of ${viewModel.wordsFor(debt.principal)}'
              : '${viewModel.wordsFor(debt.settled)} of '
                    '${viewModel.wordsFor(debt.principal)} ${backWord(debt.kind)}',
          style: SpendWiseType.meta,
        ),
      ],
    );
  }

  static Widget _segment(String name, Color color) => DecoratedBox(
    key: ValueKey('loan-share-$name'),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(5),
    ),
    child: const SizedBox(height: 10),
  );
}
