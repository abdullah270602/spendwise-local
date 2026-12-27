import 'package:flutter/material.dart';

import '../../app/money_words.dart';
import '../../app/theme.dart';
import '../../widgets/money_figure.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';

/// What came in and went out in one currency.
typedef CurrencyFlow = ({String currency, int inMinor, int outMinor});

/// Text large enough that figures stop sharing a line.
bool _large(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) > 1.3;

/// The answer above the list: what can be spent now, and what came in against
/// what went out.
class LedgerSummary extends StatelessWidget {
  const LedgerSummary({
    super.key,
    required this.balances,
    required this.flows,
    this.review,
  });

  /// One for each currency, the home one first. A lone one is not named: there
  /// is nothing to tell it from.
  final List<MoneyViewData> balances;
  final List<CurrencyFlow> flows;
  final Widget? review;

  @override
  Widget build(BuildContext context) {
    final named = balances.length > 1;
    final chip = review == null
        ? null
        : MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: review!,
          );
    final under = named && _large(context);
    const travel = Duration(milliseconds: 800);
    return Padding(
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
                    if (named)
                      MoneyFigure(
                        balances.first,
                        style: SpendWiseType.figure,
                        travel: travel,
                      )
                    else
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: AnimatedMinor(
                          balances.first.minorUnits,
                          duration: travel,
                          style: SpendWiseType.figure,
                        ),
                      ),
                  ],
                ),
              ),
              if (chip != null && !under) Flexible(flex: 0, child: chip),
            ],
          ),
          if (named) ...[
            const SizedBox(height: 7),
            Wrap(
              spacing: 22,
              runSpacing: 4,
              children: [
                for (final other in balances.skip(1))
                  MoneyFigure(
                    other,
                    style: SpendWiseType.amount,
                    travel: travel,
                  ),
              ],
            ),
          ],
          if (chip != null && under) chip,
          if (flows.any((it) => it.inMinor != 0 || it.outMinor != 0)) ...[
            SizedBox(height: named ? 12 : 10),
            LedgerFlows(flows: flows, named: named),
          ],
        ],
      ),
    );
  }
}

/// What came in and went out across the entries listed below it.
///
/// Counts debt movements, unlike the figures on Home and Insights: this heads
/// a list of what moved, and a total that left some of those rows out could
/// not be reconciled against them.
class LedgerFlows extends StatelessWidget {
  const LedgerFlows({super.key, required this.flows, required this.named});

  final List<CurrencyFlow> flows;

  /// Whether each figure has to say which currency it is.
  final bool named;

  static const _between = 16.0;

  @override
  Widget build(BuildContext context) {
    if (!named) {
      return flows.isEmpty ? const SizedBox.shrink() : _line(flows.first);
    }
    final rows = [
      for (final (word, color, of) in [
        ('In', SpendWiseColors.keep, (CurrencyFlow it) => it.inMinor),
        ('Out', SpendWiseColors.fg, (CurrencyFlow it) => it.outMinor),
      ])
        // Nothing in one direction is not worth a line saying so.
        if (flows.any((it) => of(it) != 0))
          (
            word: TextSpan(text: word, style: SpendWiseType.eyebrow),
            figures: [
              for (final flow in flows)
                of(flow) == 0
                    ? null
                    : (
                        span: moneySpan(
                          MoneyViewData(of(flow), currency: flow.currency),
                          style: SpendWiseType.rowStrong.copyWith(color: color),
                        ),
                        says: spoken(
                          formatMoney(
                            MoneyViewData(of(flow), currency: flow.currency),
                          ),
                        ),
                      ),
            ],
          ),
    ];
    final scaler = MediaQuery.textScalerOf(context);
    double wide(InlineSpan span) => TextPainter.computeWidth(
      text: span,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    );
    double column(Iterable<InlineSpan?> cells) => cells.nonNulls
        .map(wide)
        .fold(0, (widest, it) => it > widest ? it : widest);
    var width = column(rows.map((it) => it.word));
    for (var i = 0; i < flows.length; i++) {
      width += _between + column(rows.map((it) => it.figures[i]?.span));
    }
    return LayoutBuilder(
      builder: (context, space) => width > space.maxWidth || _large(context)
          // A line for each, all of them shrinking together if one has to.
          ? FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final flow in flows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: _oneLine(flow),
                    ),
                ],
              ),
            )
          : Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              defaultVerticalAlignment: TableCellVerticalAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                for (final (i, row) in rows.indexed)
                  TableRow(
                    children: [
                      Text.rich(row.word),
                      for (final figure in row.figures)
                        Padding(
                          padding: EdgeInsets.only(
                            left: _between,
                            top: i == 0 ? 0 : 3,
                          ),
                          child: figure == null
                              ? const SizedBox.shrink()
                              : Text.rich(
                                  figure.span,
                                  semanticsLabel: figure.says,
                                ),
                        ),
                    ],
                  ),
              ],
            ),
    );
  }

  static Iterable<(String, int, Color)> _ways(CurrencyFlow flow) => [
    ('In', flow.inMinor, SpendWiseColors.keep),
    ('Out', flow.outMinor, SpendWiseColors.fg),
  ].where((it) => it.$2 != 0);

  static TextSpan _way((String, int, Color) way) => TextSpan(
    text: '${way.$1}  ',
    style: SpendWiseType.eyebrow,
    children: [
      TextSpan(
        text: formatMinor(way.$2),
        style: SpendWiseType.rowStrong.copyWith(color: way.$3),
      ),
    ],
  );

  /// "PKR  In 162,600  Out 75,969".
  Widget _oneLine(CurrencyFlow flow) => Text.rich(
    TextSpan(
      text: flow.currency,
      style: SpendWiseType.eyebrow,
      children: [
        for (final way in _ways(flow)) ...[
          const TextSpan(text: '\u2003'),
          _way(way),
        ],
      ],
    ),
    maxLines: 1,
    softWrap: false,
    semanticsLabel: [
      for (final (word, minor, _) in _ways(flow))
        '$word ${spoken(formatMoney(MoneyViewData(minor, currency: flow.currency)))}',
    ].join(', '),
  );

  Widget _line(CurrencyFlow flow) => Wrap(
    spacing: 22,
    runSpacing: 2,
    children: [for (final way in _ways(flow)) Text.rich(_way(way))],
  );
}
