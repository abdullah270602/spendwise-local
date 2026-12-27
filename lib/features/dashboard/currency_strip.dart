import 'package:flutter/material.dart';

import '../../app/currencies.dart';
import '../../app/money_words.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/currency_kit.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';

/// What there is to spend in each currency, and which of them Home is showing.
///
/// The same figures as Accounts, to the digit: Home's own is only what is left
/// of the month, and the two are seen together here.
class CurrencyStrip extends StatelessWidget {
  const CurrencyStrip({
    super.key,
    required this.viewModel,
    required this.selected,
    required this.onSelected,
  });

  final SpendWiseViewModel viewModel;
  final String selected;
  final ValueChanged<String> onSelected;

  static const _inset = 4.0;

  @override
  Widget build(BuildContext context) {
    final sums = viewModel.balances;
    final stands = typeStacks(context);
    const style = TextStyle(
      fontFamily: SpendWiseType.sans,
      fontSize: 14.5,
      fontWeight: FontWeight.w600,
      height: 1.3,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    MoneyViewData money(CurrencyBalance sum) =>
        MoneyViewData(sum.available, currency: sum.currency);
    // Room by the width of what is in it: a long figure takes some from a
    // short one before either has to shrink.
    final widths = wordWidths(context, [
      for (final sum in sums) formatMoney(money(sum), cents: false),
    ], style);
    final shares = stands
        ? List.filled(sums.length, 1)
        : [for (final width in widths) width.ceil() + 24];
    final chosen = sums.indexWhere((sum) => sum.currency == selected);

    Widget segment(CurrencyBalance sum) {
      final here = sum.currency == selected;
      final figure = money(sum);
      return MergeSemantics(
        child: Semantics(
          button: true,
          selected: here,
          inMutuallyExclusiveGroup: true,
          label:
              'Available to spend, '
              '${spoken(formatMoney(figure, cents: false))}. '
              'Shows ${currencyWord(sum.currency)} on Home.',
          child: InkWell(
            customBorder: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(stands ? 22 : 24),
            ),
            onTap: here ? null : () => onSelected(sum.currency),
            child: ExcludeSemantics(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: stands ? 18 : 10),
                child: Align(
                  alignment: stands ? Alignment.centerLeft : Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AnimatedDefaultTextStyle(
                      duration: Motion.of(context, Motion.base),
                      style: style.copyWith(
                        color: here ? SpendWiseColors.fg : SpendWiseColors.dim,
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            if (figure.minorUnits < 0)
                              const TextSpan(text: '−'),
                            TextSpan(
                              text: '${sum.currency}\u00A0',
                              style: TextStyle(
                                fontSize: 14.5 * .86,
                                fontWeight: FontWeight.w500,
                                color: SpendWiseColors.dim,
                              ),
                            ),
                            TextSpan(text: formatAmount(figure, cents: false)),
                          ],
                        ),
                        maxLines: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ExcludeSemantics(child: Eyebrow('Available to spend')),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: ShapeDecoration(
            color: SpendWiseColors.ground.raised,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(stands ? 22 : 24),
            ),
          ),
          child: SizedBox(
            height: stands ? sums.length * 56 + 2 * _inset : 48,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.all(_inset),
                    child: TravellingPill(
                      shares: shares,
                      selected: chosen,
                      color: SpendWiseColors.fg.withValues(alpha: .10),
                      axis: stands ? Axis.vertical : Axis.horizontal,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(stands ? 18 : 20),
                      ),
                    ),
                  ),
                ),
                // Over the whole height of the track, for a thumb.
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: _inset,
                    vertical: stands ? _inset : 0,
                  ),
                  child: Flex(
                    direction: stands ? Axis.vertical : Axis.horizontal,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, sum) in sums.indexed)
                        Expanded(flex: shares[i], child: segment(sum)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
