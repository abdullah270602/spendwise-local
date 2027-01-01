import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/month_grid.dart';
import '../../widgets/sheet.dart';
import '../../widgets/currency_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'spending_analytics.dart';

/// Asks what stretch of time Insights reads. One tap answers it and the sheet
/// goes, because what was chosen is drawn on the page right behind it. Null
/// when it was dismissed.
Future<InsightsPeriod?> pickInsightsPeriod(
  BuildContext context, {
  required InsightsPeriod current,
  required DateTime first,
}) => showEntrySheet(context, (context) {
  final dates = current.dates;
  final now = DateTime.now();
  final ownDates = dates != null && !dates.isMonth;

  Widget shortcut(AnalyticsResolution value) => MonthCell(
    label: value.shortLabel,
    selected: current.resolution == value,
    filled: true,
    onTap: () => Navigator.pop(context, (resolution: value, dates: null)),
  );

  return SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        0,
        SpendWiseTheme.gutter,
        20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final pair in const [
            [AnalyticsResolution.thisWeek, AnalyticsResolution.thisMonth],
            [AnalyticsResolution.months, AnalyticsResolution.years],
          ])
            if (typeStacks(context))
              for (final value in pair)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: shortcut(value),
                )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(child: shortcut(pair.first)),
                    const SizedBox(width: 8),
                    Expanded(child: shortcut(pair.last)),
                  ],
                ),
              ),
          const SizedBox(height: 14),
          MonthGrid(
            current: dates != null && dates.isMonth ? dates.first : null,
            first: first,
            // This month has a button of its own, so what is looked for here is
            // behind it: in January that is the year before.
            opensOn: dates?.first ?? DateTime(now.year, now.month - 1),
            onPick: (month) => Navigator.pop(context, periodOfMonth(month)),
          ),
          const SizedBox(height: 14),
          MonthCell(
            label: ownDates ? dates.words() : 'Pick two dates',
            selected: ownDates,
            filled: true,
            onTap: () async {
              final picked = await _pickDates(context, dates, first);
              if (picked != null && context.mounted) {
                Navigator.pop(context, picked);
              }
            },
          ),
        ],
      ),
    ),
  );
});

Future<InsightsPeriod?> _pickDates(
  BuildContext context,
  DateSpan? dates,
  DateTime earliest,
) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final picked = await showDateRangePicker(
    context: context,
    firstDate: earliest,
    lastDate: today,
    currentDate: today,
    initialDateRange: dates != null && !dates.first.isBefore(earliest)
        ? DateTimeRange(start: dates.first, end: dates.last)
        : null,
    helpText: 'The first day, then the last',
    saveText: 'Show',
  );
  if (picked == null) return null;
  final span = (first: picked.start, last: picked.end);
  return span.isMonth
      ? periodOfMonth(span.first)
      : (resolution: AnalyticsResolution.dates, dates: span);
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
