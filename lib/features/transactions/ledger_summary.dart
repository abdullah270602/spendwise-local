import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/shape_kit.dart';

/// The answer above the list: what can be spent now, and what came in against
/// what went out.
class LedgerSummary extends StatelessWidget {
  const LedgerSummary({
    super.key,
    required this.balance,
    required this.moneyIn,
    required this.moneyOut,
    this.review,
  });

  final int balance;
  final int moneyIn;
  final int moneyOut;
  final Widget? review;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      SpendWiseTheme.gutter,
      14,
      SpendWiseTheme.gutter,
      0,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Eyebrow('Balance now'),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: AnimatedMinor(
                      balance,
                      duration: const Duration(milliseconds: 800),
                      style: SpendWiseType.figure,
                    ),
                  ),
                ],
              ),
            ),
            if (review != null)
              Flexible(
                flex: 0,
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: review!,
                ),
              ),
          ],
        ),
        if (moneyIn != 0 || moneyOut != 0) ...[
          const SizedBox(height: 10),
          LedgerFlows(moneyIn: moneyIn, moneyOut: moneyOut),
        ],
      ],
    ),
  );
}

/// What came in and went out across the entries listed below it.
///
/// Counts debt movements, unlike the figures on Home and Insights: this heads
/// a list of what moved, and a total that left some of those rows out could
/// not be reconciled against them.
class LedgerFlows extends StatelessWidget {
  const LedgerFlows({super.key, required this.moneyIn, required this.moneyOut});

  final int moneyIn;
  final int moneyOut;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 22,
    runSpacing: 2,
    children: [
      for (final (word, minor, color) in [
        ('In', moneyIn, SpendWiseColors.keep),
        ('Out', moneyOut, SpendWiseColors.fg),
      ])
        // Nothing in one direction is not worth a line saying so.
        if (minor != 0)
          Text.rich(
            TextSpan(
              text: '$word  ',
              style: SpendWiseType.eyebrow,
              children: [
                TextSpan(
                  text: formatMinor(minor),
                  style: SpendWiseType.rowStrong.copyWith(color: color),
                ),
              ],
            ),
          ),
    ],
  );
}
