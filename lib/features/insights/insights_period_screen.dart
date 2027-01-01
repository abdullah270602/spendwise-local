import 'package:flutter/material.dart';

import '../../app/currencies.dart';
import '../../widgets/chooser_kit.dart';
import '../../widgets/month_grid.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'category_ranking.dart' show SpentFigure;
import 'day_columns.dart';
import 'spending_analytics.dart';

/// What stretch of time Insights reads.
///
/// A chooser rather than a segmented control in the header: named honestly,
/// four periods do not fit across a phone, and a month or any two dates are
/// picked from here as well.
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
  final InsightsPeriod selected;
  final ValueChanged<InsightsPeriod> onSelected;

  @override
  State<InsightsPeriodScreen> createState() => _InsightsPeriodScreenState();
}

class _InsightsPeriodScreenState extends State<InsightsPeriodScreen> {
  late InsightsPeriod period = widget.selected;

  void _take(InsightsPeriod value) {
    if (value == period) return;
    setState(() => period = value);
    widget.onSelected(value);
  }

  void _choose(AnalyticsResolution value) =>
      _take((resolution: value, dates: null));

  Future<void> _pickDates(DateTime earliest) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: earliest,
      lastDate: today,
      currentDate: today,
      initialDateRange: switch (period.dates) {
        final it? when !it.first.isBefore(earliest) => DateTimeRange(
          start: it.first,
          end: it.last,
        ),
        _ => null,
      },
      helpText: 'The first day, then the last',
      saveText: 'Show',
    );
    if (picked == null || !mounted) return;
    final dates = (first: picked.start, last: picked.end);
    _take(
      dates.isMonth
          ? periodOfMonth(dates.first)
          : (resolution: AnalyticsResolution.dates, dates: dates),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Computed from the real ledger at the real resolution, so the preview
    // cannot describe a period the screen would then draw differently.
    final resolution = period.resolution;
    final dates = period.dates;
    final earliest = firstEntryOf(widget.viewModel);
    final analytics = SpendingAnalytics.calculate(
      transactions: widget.viewModel.transactions,
      currency: widget.currency,
      resolution: resolution,
      dates: dates,
    );

    return ChooserScreen(
      title: 'Choose a period',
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
          label: 'One month',
          children: [
            MonthGrid(
              current: dates != null && dates.isMonth
                  ? dates.first
                  : resolution == AnalyticsResolution.thisMonth
                  ? DateTime(DateTime.now().year, DateTime.now().month)
                  : null,
              first: earliest,
              onPick: (month) => _take(periodOfMonth(month)),
            ),
          ],
        ),
        ChoiceGroup(
          label: 'Any dates',
          children: [
            ChoiceRow(
              title: dates != null && !dates.isMonth
                  ? dates.words()
                  : 'Pick two dates',
              detail: 'Against as many days just before them',
              selected: dates != null && !dates.isMonth,
              onTap: () => _pickDates(earliest),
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

/// The day the ledger starts on, which is as far back as anything looks.
DateTime firstEntryOf(SpendWiseViewModel viewModel) {
  final now = DateTime.now();
  final first = viewModel.transactions.fold(now, (first, item) {
    final at = item.occurredAt.toLocal();
    return at.isBefore(first) ? at : first;
  });
  return DateTime(first.year, first.month, first.day);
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
      Eyebrow(
        'Spent, ${(resolution: analytics.resolution, dates: analytics.dates).inLine}',
      ),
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
