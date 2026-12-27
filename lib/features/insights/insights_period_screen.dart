import 'package:flutter/material.dart';

import '../../app/currencies.dart';
import '../../widgets/chooser_kit.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'category_ranking.dart' show SpentFigure;
import 'day_columns.dart';
import 'spending_analytics.dart';

/// How far back Insights looks.
///
/// A chooser rather than a segmented control in the header: named honestly,
/// four periods do not fit across a phone.
class InsightsPeriodScreen extends StatefulWidget {
  const InsightsPeriodScreen({
    super.key,
    required this.viewModel,
    required this.currency,
    required this.selected,
    required this.onSelected,
  });

  final SpendWiseViewModel viewModel;
  final String currency;
  final AnalyticsResolution selected;
  final ValueChanged<AnalyticsResolution> onSelected;

  @override
  State<InsightsPeriodScreen> createState() => _InsightsPeriodScreenState();
}

class _InsightsPeriodScreenState extends State<InsightsPeriodScreen> {
  late AnalyticsResolution resolution = widget.selected;

  void _choose(AnalyticsResolution value) {
    if (value == resolution) return;
    setState(() => resolution = value);
    widget.onSelected(value);
  }

  @override
  Widget build(BuildContext context) {
    // Computed from the real ledger at the real resolution, so the preview
    // cannot describe a period the screen would then draw differently.
    final analytics = SpendingAnalytics.calculate(
      transactions: widget.viewModel.transactions,
      currency: widget.currency,
      resolution: resolution,
    );

    return ChooserScreen(
      title: 'How far back Insights looks',
      preview: _PeriodPreview(
        analytics,
        named: widget.viewModel.keepsManyCurrencies,
      ),
      children: [
        ChoiceGroup(
          label: 'The period you are in',
          caption: 'Compared against the same stretch of the one before.',
          first: true,
          children: [
            ChoiceRow(
              title: 'This week',
              detail: 'Monday to today',
              selected: resolution == AnalyticsResolution.thisWeek,
              onTap: () => _choose(AnalyticsResolution.thisWeek),
            ),
            ChoiceRow(
              title: 'This month',
              detail: 'The 1st to today',
              selected: resolution == AnalyticsResolution.thisMonth,
              onTap: () => _choose(AnalyticsResolution.thisMonth),
            ),
          ],
        ),
        ChoiceGroup(
          label: 'Further back',
          children: [
            ChoiceRow(
              title: AnalyticsResolution.months.shortLabel,
              detail: 'Against the twelve before them',
              selected: resolution == AnalyticsResolution.months,
              onTap: () => _choose(AnalyticsResolution.months),
            ),
            ChoiceRow(
              title: AnalyticsResolution.years.shortLabel,
              detail: 'Up to the last six, one column a year',
              selected: resolution == AnalyticsResolution.years,
              onTap: () => _choose(AnalyticsResolution.years),
            ),
          ],
        ),
      ],
    );
  }
}

/// What the period actually changes, drawn with the columns Insights draws.
class _PeriodPreview extends StatelessWidget {
  const _PeriodPreview(this.analytics, {required this.named});

  final bool named;

  final SpendingAnalytics analytics;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Eyebrow('Spent, ${analytics.resolution.shortLabel.toLowerCase()}'),
      const SizedBox(height: 4),
      SpentFigure(
        analytics.totalSpendingMinor,
        currency: named ? analytics.currency : null,
      ),
      const SizedBox(height: 20),
      DayColumns(analytics: analytics, height: 96),
    ],
  );
}
