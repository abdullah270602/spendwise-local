import 'package:flutter/material.dart';

import '../../app/currencies.dart';
import '../../app/money_words.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/currency_kit.dart';
import '../../widgets/money_figure.dart';
import '../shell/spendwise_view_model.dart';

/// What came in and went out in one currency.
typedef CurrencyFlow = ({String currency, int inMinor, int outMinor});

/// What came in and what went out across the entries listed below it, in one
/// currency at a time.
///
/// Turning to another currency changes what is added up and never what is
/// listed, so nothing is lost by it. A figure in the list that is not part of
/// these two is grey. The balance is not here: it is the answer on Home and
/// Accounts, and this is about what moved.
///
/// Counts debt movements, unlike the figures on Home and Insights: this heads
/// a list of what moved, and a total that left some of those rows out could
/// not be reconciled against them.
class LedgerSummary extends StatelessWidget {
  const LedgerSummary({
    super.key,
    required this.viewModel,
    required this.flows,
    required this.reading,
    required this.onTurn,
    this.from,
    this.review,
  });

  final SpendWiseViewModel viewModel;

  /// One for each currency something moved in. Those are the ones to choose
  /// from, and with none there are no figures.
  final List<CurrencyFlow> flows;

  /// The one being read, which is one of them.
  final String reading;
  final ValueChanged<String> onTurn;

  /// What was last read here, where the figures are to count on from it.
  final CurrencyFlow? from;
  final Widget? review;

  @override
  Widget build(BuildContext context) {
    final large = typeStacks(context);
    final flow = flows.where((it) => it.currency == reading).firstOrNull;
    final chip = review == null
        ? null
        : MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: review!,
          );
    final toggle = flows.length < 2
        ? null
        : CurrencyToggle(
            selected: reading,
            among: [for (final it in flows) it.currency],
            onSelected: onTurn,
            wide: large,
          );
    final figures = flow == null ? null : _figures(flow, large: large);
    // The way to Review stands beside whatever is last, and under it when the
    // type leaves no room.
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        12,
        SpendWiseTheme.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (large) ...[
            ?figures,
            ?toggle,
            if (chip != null)
              Align(alignment: Alignment.centerLeft, child: chip),
          ] else ...[
            if (figures != null)
              Row(
                children: [
                  Expanded(child: figures),
                  if (toggle == null) ?chip,
                ],
              ),
            if (toggle != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: toggle,
                      ),
                    ),
                    ?chip,
                  ],
                ),
              )
            else if (figures == null && chip != null)
              Align(alignment: Alignment.centerRight, child: chip),
          ],
        ],
      ),
    );
  }

  Widget _figures(CurrencyFlow flow, {required bool large}) {
    final before = from?.currency == flow.currency ? from : null;
    final ways = [
      for (final (word, minor, was, color) in [
        ('In', flow.inMinor, before?.inMinor, SpendWiseColors.keep),
        ('Out', flow.outMinor, before?.outMinor, SpendWiseColors.fg),
      ])
        (
          word: Text(word, style: SpendWiseType.eyebrow),
          figure: _Figure(
            viewModel: viewModel,
            word: word,
            money: MoneyViewData(minor, currency: flow.currency),
            from: was,
            color: minor == 0 ? SpendWiseColors.dim : color,
            said: flows.length > 1,
            snug: !large,
          ),
        ),
    ];
    // Two halves of a line, or a line each.
    return large
        ? Table(
            columnWidths: const {0: IntrinsicColumnWidth()},
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              for (final way in ways)
                TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: ExcludeSemantics(child: way.word),
                    ),
                    way.figure,
                  ],
                ),
            ],
          )
        : FittedBox(
            // The two shrink together, so that neither looks the lesser for
            // its length.
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                for (final (i, way) in ways.indexed)
                  Container(
                    // Wide enough that Out stays put from one amount, or one
                    // currency, to the next.
                    constraints: BoxConstraints(
                      minWidth: i > 0
                          ? 0
                          : flows.length > 1
                          ? 140
                          : 104,
                    ),
                    margin: EdgeInsets.only(right: i > 0 ? 14 : 22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(child: way.word),
                        const SizedBox(height: 2),
                        way.figure,
                      ],
                    ),
                  ),
              ],
            ),
          );
  }
}

/// One of the two, written as the rows below write theirs: bare in the home
/// currency and named in any other. It counts from one amount to the next, and
/// crossfades from one currency to another.
class _Figure extends StatelessWidget {
  const _Figure({
    required this.viewModel,
    required this.word,
    required this.money,
    required this.from,
    required this.color,
    required this.said,
    required this.snug,
  });

  final SpendWiseViewModel viewModel;
  final String word;
  final MoneyViewData money;

  /// Where it counts from when it is first shown, or null to stand at once.
  final int? from;
  final Color color;

  /// Whether a screen reader is told the currency even when it is the home one.
  final bool said;

  /// Beside the other one, rather than on a line of its own.
  final bool snug;

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        '$word, '
        '${said ? spoken(formatMoney(money)) : spoken(viewModel.wordsFor(money))}',
    excludeSemantics: true,
    child: Turning(
      turn: money.currency,
      snug: snug,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<int>(
          tween: IntTween(begin: from, end: money.minorUnits),
          duration: Motion.of(context, Motion.slow),
          curve: Motion.curve,
          builder: (context, minor, _) => Text.rich(
            figureSpan(
              viewModel.wordsFor(
                MoneyViewData(
                  // Between two whole amounts it passes through whole ones.
                  money.minorUnits % 100 == 0 ? minor ~/ 100 * 100 : minor,
                  currency: money.currency,
                ),
              ),
              style: SpendWiseType.amount.copyWith(fontSize: 24, color: color),
            ),
            maxLines: 1,
            softWrap: false,
          ),
        ),
      ),
    ),
  );
}
