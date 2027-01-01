import 'package:intl/intl.dart';

import '../shell/spendwise_view_model.dart';

/// How far back a reading looks, and how finely it is cut.
///
/// The two day windows are aligned to the calendar rather than rolling back
/// from today, because that is what their names claim. A rolling thirty days
/// labelled "This month" would, on the 3rd, be showing you almost all of last
/// month under this month's name — the exact class of quiet mismatch this
/// app exists to not produce.
///
/// [dates] is a stretch somebody picked, and goes with a [DateSpan] that says
/// which. Every other one is counted from today.
enum AnalyticsResolution { thisWeek, thisMonth, months, years, dates }

/// Two days and everything between them, both of them counted.
typedef DateSpan = ({DateTime first, DateTime last});

extension DateSpanCopy on DateSpan {
  int get days =>
      DateTime.utc(
        last.year,
        last.month,
        last.day,
      ).difference(DateTime.utc(first.year, first.month, first.day)).inDays +
      1;

  /// The 1st to the last of one month, which is then called by its name.
  bool get isMonth =>
      first.day == 1 &&
      first.year == last.year &&
      first.month == last.month &&
      last.day == DateTime(last.year, last.month + 1, 0).day;

  /// "November", "3 – 17 Nov", "28 Oct – 3 Nov". A year is said only where it
  /// is not this one.
  String words({DateTime? now}) {
    final year = (now ?? DateTime.now()).year;
    final far = last.year != year || first.year != year;
    if (isMonth) {
      return DateFormat(far ? 'MMMM yyyy' : 'MMMM').format(first);
    }
    final end = DateFormat(far ? 'd MMM yyyy' : 'd MMM').format(last);
    if (first == last) return end;
    final begin = first.year != last.year
        ? DateFormat('d MMM yyyy')
        : first.month != last.month
        ? DateFormat('d MMM')
        : DateFormat('d');
    return '${begin.format(first)} – $end';
  }

  /// The stretch this is measured against: the month before a month, and for
  /// anything else as many days, ending the day before it starts.
  DateSpan get previous => isMonth
      ? _monthOf(DateTime(first.year, first.month - 1))
      : (
          first: DateTime(first.year, first.month, first.day - days),
          last: DateTime(first.year, first.month, first.day - 1),
        );

  DateSpan get next => isMonth
      ? _monthOf(DateTime(first.year, first.month + 1))
      : (
          first: DateTime(last.year, last.month, last.day + 1),
          last: DateTime(last.year, last.month, last.day + days),
        );
}

DateSpan _monthOf(DateTime month) => (
  first: DateTime(month.year, month.month),
  last: DateTime(month.year, month.month + 1, 0),
);

/// What Insights is reading: how it looks back, and the dates where somebody
/// picked them.
typedef InsightsPeriod = ({AnalyticsResolution resolution, DateSpan? dates});

/// A whole month. The one still running is "This month", so that it stays
/// that and is compared as that.
InsightsPeriod periodOfMonth(DateTime month, {DateTime? now}) {
  final today = now ?? DateTime.now();
  return month.year == today.year && month.month == today.month
      ? (resolution: AnalyticsResolution.thisMonth, dates: null)
      : (resolution: AnalyticsResolution.dates, dates: _monthOf(month));
}

/// The stretch of the same length just before or after [period]. Null where
/// there is none: it has not happened yet, or the period is not a stretch that
/// steps.
InsightsPeriod? stepPeriod(
  InsightsPeriod period, {
  required bool back,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final today = DateTime(at.year, at.month, at.day);
  final week = (
    first: DateTime(today.year, today.month, today.day - today.weekday + 1),
    last: DateTime(today.year, today.month, today.day - today.weekday + 7),
  );
  final span = switch (period.resolution) {
    AnalyticsResolution.thisWeek => week,
    AnalyticsResolution.thisMonth => _monthOf(today),
    AnalyticsResolution.dates => period.dates,
    AnalyticsResolution.months || AnalyticsResolution.years => null,
  };
  if (span == null) return null;
  final to = back ? span.previous : span.next;
  if (to.isMonth && !to.first.isAfter(today)) {
    return periodOfMonth(to.first, now: today);
  }
  if (to == week) {
    return (resolution: AnalyticsResolution.thisWeek, dates: null);
  }
  return to.last.isAfter(today)
      ? null
      : (resolution: AnalyticsResolution.dates, dates: to);
}

extension InsightsPeriodCopy on InsightsPeriod {
  String get label => dates?.words() ?? resolution.shortLabel;

  /// The same, after a comma.
  String get inLine => dates?.words() ?? resolution.shortLabel.toLowerCase();

  /// The stretch itself, in the middle of a sentence.
  String get within => dates?.words() ?? resolution.within;
}

extension AnalyticsResolutionCopy on AnalyticsResolution {
  String get shortLabel => switch (this) {
    AnalyticsResolution.thisWeek => 'This week',
    AnalyticsResolution.thisMonth => 'This month',
    AnalyticsResolution.months => 'Last twelve months',
    AnalyticsResolution.years => 'Year by year',
    AnalyticsResolution.dates => 'Chosen dates',
  };

  /// The stretch itself, in the middle of a sentence.
  String get within => switch (this) {
    AnalyticsResolution.thisWeek => 'this week',
    AnalyticsResolution.thisMonth => 'this month',
    AnalyticsResolution.months => 'the last twelve months',
    AnalyticsResolution.years => 'the last six years',
    AnalyticsResolution.dates => 'the chosen dates',
  };

  /// What the comparison is made against, to follow "4,200 less than". Null
  /// where there is no earlier stretch to compare with.
  String? get before => switch (this) {
    AnalyticsResolution.thisWeek => 'this point last week',
    AnalyticsResolution.thisMonth => 'this point last month',
    AnalyticsResolution.months => 'the twelve months before',
    AnalyticsResolution.years => null,
    AnalyticsResolution.dates => 'the days before',
  };
}

final class AnalyticsBucket {
  const AnalyticsBucket({
    required this.start,
    required this.label,
    required this.spendingMinor,
    required this.incomeMinor,
  });

  final DateTime start;
  final String label;
  final int spendingMinor;
  final int incomeMinor;
}

final class CategoryAnalytics {
  const CategoryAnalytics({
    required this.category,
    required this.amountMinor,
    required this.fraction,
    this.previousAmountMinor = 0,
  });

  final String category;
  final int amountMinor;
  final double fraction;

  /// What this category cost over the comparison window.
  ///
  /// Zero means one of two different things — nothing was spent, or the
  /// category did not exist yet — and the difference matters, so ask
  /// [isNew] rather than reading a percentage off a zero.
  final int previousAmountMinor;

  int get changeMinor => amountMinor - previousAmountMinor;

  /// First seen this period. There is no percentage to quote: everything is
  /// an infinite rise from nothing, which is a true statement that tells a
  /// reader nothing.
  bool get isNew => previousAmountMinor == 0 && amountMinor > 0;

  /// Spent on last period and not this one.
  bool get isStopped => amountMinor == 0 && previousAmountMinor > 0;

  /// Null where no honest percentage exists.
  double? get changePercent {
    if (previousAmountMinor == 0) return null;
    return changeMinor / previousAmountMinor * 100;
  }
}

final class SpendingAnalytics {
  const SpendingAnalytics({
    required this.resolution,
    required this.category,
    required this.buckets,
    required this.categories,
    required this.categoryChanges,
    required this.weekdaySpending,
    required this.totalSpendingMinor,
    required this.totalIncomeMinor,
    required this.previousSpendingMinor,
    required this.endExclusive,
    required this.currency,
    this.comparable = false,
    this.dates,
  });

  final AnalyticsResolution resolution;

  /// Which dates, where they were picked.
  final DateSpan? dates;
  final String? category;
  final List<AnalyticsBucket> buckets;

  /// More columns than this are too thin to touch, so a longer stretch is cut
  /// into months.
  static const _mostDays = 62;

  /// The unit one column covers.
  String get cadence => switch (resolution) {
    AnalyticsResolution.thisWeek || AnalyticsResolution.thisMonth => 'day',
    AnalyticsResolution.months => 'month',
    AnalyticsResolution.years => 'year',
    AnalyticsResolution.dates => dates!.days <= _mostDays ? 'day' : 'month',
  };

  /// What the comparison is made against, to follow "4,200 less than". Null
  /// where there is no earlier stretch to compare with.
  String? get before => switch (dates) {
    null => resolution.before,
    final span when span.isMonth => span.previous.words(),
    final span when span.days == 1 => 'the day before',
    final span => 'the ${span.days} days before',
  };

  /// What this period cost, by category, largest first. Only categories with
  /// spending in it — this answers "where your money went", and a category
  /// nothing went to did not receive any.
  final List<CategoryAnalytics> categories;

  /// The same categories seen against the period before, largest movement in
  /// money first. This is a different list on purpose: it must include a
  /// category that was spent on last period and abandoned this one, which is
  /// exactly the thing [categories] cannot contain.
  final List<CategoryAnalytics> categoryChanges;

  final List<int> weekdaySpending;
  final int totalSpendingMinor;
  final int totalIncomeMinor;
  final int previousSpendingMinor;

  /// Midnight after the last day counted.
  final DateTime endExclusive;
  final String currency;

  /// Whether the ledger was already being kept when the comparison window
  /// opened. Half a month of records set against a whole one is not a rise.
  final bool comparable;

  /// Whether today is the last day in it, and not one long over.
  bool get running {
    final now = DateTime.now();
    return dates == null ||
        dates!.last == DateTime(now.year, now.month, now.day);
  }

  /// Buckets the whole period will have, including days still to come.
  int get slots => switch (resolution) {
    AnalyticsResolution.thisWeek => 7,
    AnalyticsResolution.thisMonth => DateTime(
      buckets.first.start.year,
      buckets.first.start.month + 1,
      0,
    ).day,
    _ => buckets.length,
  };

  /// This period's spending in [category], newest first. The same rule the
  /// totals above are added up by, so the list always sums to the figure.
  List<TransactionViewData> entriesFor(
    String category,
    List<TransactionViewData> transactions,
  ) => [
    for (final item in everSpentOn(category, transactions, currency))
      if (!item.occurredAt.toLocal().isBefore(buckets.first.start) &&
          item.occurredAt.toLocal().isBefore(endExclusive))
        item,
  ];

  /// The same, over all the time there is.
  static List<TransactionViewData> everSpentOn(
    String category,
    List<TransactionViewData> transactions,
    String currency,
  ) => [
    for (final item in transactions)
      if (item.category == category &&
          item.kind == TransactionKind.expense &&
          !item.isLoanMovement &&
          item.countsIn(currency))
        item,
  ]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));

  double? get spendingChangePercent {
    if (previousSpendingMinor == 0) return null;
    return (totalSpendingMinor - previousSpendingMinor) /
        previousSpendingMinor *
        100;
  }

  int get netMinor => totalIncomeMinor - totalSpendingMinor;

  static SpendingAnalytics calculate({
    required List<TransactionViewData> transactions,
    required AnalyticsResolution resolution,
    required String currency,
    String? category,
    DateSpan? dates,
    DateTime? now,
  }) {
    final anchor = now ?? DateTime.now();
    final localNow = DateTime(anchor.year, anchor.month, anchor.day);
    final span = resolution == AnalyticsResolution.dates
        ? dates ?? (first: DateTime(anchor.year, anchor.month), last: localNow)
        : null;
    final starts = span == null
        ? _bucketStarts(resolution, localNow, transactions)
        : _spanStarts(span);
    final start = starts.first;
    final endExclusive = span == null
        ? localNow.add(const Duration(days: 1))
        : DateTime(span.last.year, span.last.month, span.last.day + 1);
    // The comparison period is the same stretch of the previous calendar
    // unit, cut to the number of days that have elapsed in this one -- so on
    // the 3rd, "this month" is measured against the first three days of last
    // month, not against the whole of it. Comparing three days against thirty
    // would report a collapse in spending at the start of every month.
    final elapsedDays = starts.length;
    final previousStart = switch (resolution) {
      AnalyticsResolution.thisWeek => DateTime(
        start.year,
        start.month,
        start.day - 7,
      ),
      AnalyticsResolution.thisMonth => DateTime(start.year, start.month - 1),
      AnalyticsResolution.months => DateTime(start.year - 1, start.month),
      AnalyticsResolution.years => start,
      AnalyticsResolution.dates => span!.previous.first,
    };
    final previousEndExclusive = switch (resolution) {
      AnalyticsResolution.thisWeek || AnalyticsResolution.thisMonth =>
        _matchingLength(resolution, previousStart, elapsedDays),
      AnalyticsResolution.months => DateTime(
        endExclusive.year - 1,
        endExclusive.month,
        endExclusive.day,
      ),
      AnalyticsResolution.years || AnalyticsResolution.dates => start,
    };
    final spending = List<int>.filled(starts.length, 0);
    final income = List<int>.filled(starts.length, 0);
    final weekdays = List<int>.filled(7, 0);
    final categoryTotals = <String, int>{};
    final previousCategoryTotals = <String, int>{};
    var previousSpending = 0;
    var comparable = false;
    final recordedBy = DateTime(
      previousStart.year,
      previousStart.month,
      previousStart.day + 1,
    );

    for (final transaction in transactions) {
      comparable |= transaction.occurredAt.toLocal().isBefore(recordedBy);
      // Lending is not spending and borrowing is not income, on this screen
      // for the same reason as on Home: the money is coming back.
      if (transaction.isLoanMovement || !transaction.countsIn(currency)) {
        continue;
      }
      final occurred = transaction.occurredAt.toLocal();
      final amount = transaction.amount.minorUnits.abs();
      final categoryMatches =
          category == null || transaction.category == category;
      if (transaction.kind == TransactionKind.expense &&
          !occurred.isBefore(previousStart) &&
          occurred.isBefore(previousEndExclusive)) {
        // Per category, the comparison period is collected whole, exactly as
        // the current one is: a screen filtered to Groceries still has to be
        // able to say what everything else did.
        previousCategoryTotals.update(
          transaction.category,
          (value) => value + amount,
          ifAbsent: () => amount,
        );
        if (categoryMatches) previousSpending += amount;
      }
      if (occurred.isBefore(start) || !occurred.isBefore(endExclusive)) {
        continue;
      }
      final index = _bucketIndex(occurred, starts, resolution);
      if (index < 0) continue;
      if (transaction.kind == TransactionKind.expense) {
        categoryTotals.update(
          transaction.category,
          (value) => value + amount,
          ifAbsent: () => amount,
        );
        if (categoryMatches) {
          spending[index] += amount;
          weekdays[occurred.weekday - 1] += amount;
        }
      } else if (transaction.kind == TransactionKind.income &&
          category == null) {
        income[index] += amount;
      }
    }

    final totalSpending = spending.fold<int>(0, (sum, value) => sum + value);
    final totalIncome = income.fold<int>(0, (sum, value) => sum + value);
    final allCategorySpending = categoryTotals.values.fold<int>(
      0,
      (sum, value) => sum + value,
    );
    final categories =
        categoryTotals.entries
            .map(
              (entry) => CategoryAnalytics(
                category: entry.key,
                amountMinor: entry.value,
                fraction: allCategorySpending == 0
                    ? 0
                    : entry.value / allCategorySpending,
              ),
            )
            .toList()
          ..sort((a, b) => b.amountMinor.compareTo(a.amountMinor));

    // Every category that took money in either period. A category that was
    // spent on last month and abandoned this one is absent from
    // `categoryTotals` entirely, and "you stopped spending on this" is one of
    // the few things a comparison exists to say.
    final movingNames = <String>{
      ...categoryTotals.keys,
      ...previousCategoryTotals.keys,
    };
    final categoryChanges =
        movingNames
            .map(
              (name) => CategoryAnalytics(
                category: name,
                amountMinor: categoryTotals[name] ?? 0,
                previousAmountMinor: previousCategoryTotals[name] ?? 0,
                fraction: allCategorySpending == 0
                    ? 0
                    : (categoryTotals[name] ?? 0) / allCategorySpending,
              ),
            )
            .toList()
          // By money moved, not by percentage. A category that went from 350
          // to 900 has risen further in percent than one that rose by 6,500
          // rupees, and only one of those is worth the top of a list.
          ..sort((a, b) => b.changeMinor.abs().compareTo(a.changeMinor.abs()));

    return SpendingAnalytics(
      resolution: resolution,
      dates: span,
      category: category,
      buckets: [
        for (var index = 0; index < starts.length; index++)
          AnalyticsBucket(
            start: starts[index],
            label: _label(starts[index], resolution),
            spendingMinor: spending[index],
            incomeMinor: income[index],
          ),
      ],
      categories: categories,
      categoryChanges: categoryChanges,
      weekdaySpending: weekdays,
      totalSpendingMinor: totalSpending,
      totalIncomeMinor: totalIncome,
      previousSpendingMinor: previousSpending,
      endExclusive: endExclusive,
      currency: currency,
      comparable: comparable && resolution.before != null,
    );
  }

  /// The days of a picked stretch, or its months when there are too many. The
  /// first month starts where the stretch does.
  static List<DateTime> _spanStarts(DateSpan span) => [
    if (span.days <= _mostDays)
      for (
        var day = span.first;
        !day.isAfter(span.last);
        day = DateTime(day.year, day.month, day.day + 1)
      )
        day
    else ...[
      span.first,
      for (
        var month = DateTime(span.first.year, span.first.month + 1);
        !month.isAfter(span.last);
        month = DateTime(month.year, month.month + 1)
      )
        month,
    ],
  ];

  static List<DateTime> _bucketStarts(
    AnalyticsResolution resolution,
    DateTime now,
    List<TransactionViewData> transactions,
  ) => switch (resolution) {
    AnalyticsResolution.thisWeek || AnalyticsResolution.thisMonth => [
      for (
        var day = _windowStart(resolution, now);
        !day.isAfter(now);
        day = DateTime(day.year, day.month, day.day + 1)
      )
        day,
    ],
    AnalyticsResolution.months => [
      for (var offset = 11; offset >= 0; offset--)
        DateTime(now.year, now.month - offset),
    ],
    AnalyticsResolution.years => [
      for (
        var year = _firstYear(transactions, now.year);
        year <= now.year;
        year++
      )
        DateTime(year),
    ],
    AnalyticsResolution.dates => throw StateError('Dates have their own'),
  };

  /// The first day of the calendar window: Monday for a week, the 1st for a
  /// month. Days are stepped through by date rather than by adding durations,
  /// so a clock change cannot land a bucket an hour either side of midnight.
  static DateTime _windowStart(AnalyticsResolution resolution, DateTime now) =>
      resolution == AnalyticsResolution.thisWeek
      ? DateTime(now.year, now.month, now.day - (now.weekday - 1))
      : DateTime(now.year, now.month);

  /// The end of the comparison window: the same number of days into the
  /// previous unit, but never past the end of it. A reading taken on the 31st
  /// cannot look at thirty-one days of February, so it stops at the 1st of
  /// March and compares the whole of the shorter month instead.
  static DateTime _matchingLength(
    AnalyticsResolution resolution,
    DateTime previousStart,
    int elapsedDays,
  ) {
    final wanted = DateTime(
      previousStart.year,
      previousStart.month,
      previousStart.day + elapsedDays,
    );
    if (resolution == AnalyticsResolution.thisWeek) return wanted;
    final unitEnd = DateTime(previousStart.year, previousStart.month + 1);
    return wanted.isAfter(unitEnd) ? unitEnd : wanted;
  }

  static int _firstYear(List<TransactionViewData> transactions, int fallback) {
    final years = transactions.map((item) => item.occurredAt.toLocal().year);
    if (years.isEmpty) return fallback;
    final earliest = years.reduce((a, b) => a < b ? a : b);
    // Clamped at both ends. The lower bound keeps a very old import from
    // drawing thirty near-empty columns. The upper bound stops a year that
    // has not happened yet from starting the window: the loop that builds
    // the buckets counts up to the current year, so an earliest year in the
    // future produced no buckets at all and `starts.first` threw. The manual
    // entry sheet accepts tomorrow's date, so this is reachable by anyone
    // filing an entry on New Year's Eve, and it crashed the whole tab.
    if (earliest > fallback) return fallback;
    return earliest < fallback - 5 ? fallback - 5 : earliest;
  }

  static int _bucketIndex(
    DateTime value,
    List<DateTime> starts,
    AnalyticsResolution resolution,
  ) {
    for (var index = starts.length - 1; index >= 0; index--) {
      if (!value.isBefore(starts[index])) return index;
    }
    return -1;
  }

  static String _label(DateTime value, AnalyticsResolution resolution) =>
      switch (resolution) {
        // A week reads by weekday; a month of days needs the date, or every
        // label repeats four times over.
        AnalyticsResolution.thisWeek => const [
          'Mon',
          'Tue',
          'Wed',
          'Thu',
          'Fri',
          'Sat',
          'Sun',
        ][value.weekday - 1],
        AnalyticsResolution.thisMonth ||
        AnalyticsResolution.dates => '${value.day}',
        AnalyticsResolution.months => const [
          'Jan',
          'Feb',
          'Mar',
          'Apr',
          'May',
          'Jun',
          'Jul',
          'Aug',
          'Sep',
          'Oct',
          'Nov',
          'Dec',
        ][value.month - 1],
        AnalyticsResolution.years => '${value.year}',
      };
}
