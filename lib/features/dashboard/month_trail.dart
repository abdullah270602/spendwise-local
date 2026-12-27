import '../../app/period_figures.dart';
import '../shell/spendwise_view_model.dart';
import 'home_savings.dart';

/// One evening of the period: what was still yours when the day closed.
class DayClose {
  const DayClose({
    required this.day,
    required this.kept,
    required this.saved,
    required this.received,
    required this.spent,
    this.exchanged = 0,
  });

  final DateTime day;

  /// Running, from the start of the period to the end of this day.
  final int kept;
  final int saved;
  final int exchanged;

  /// This day alone.
  final int received;
  final int spent;
}

/// The period Home covers, evening by evening.
///
/// Each evening is the same sum [homeFigures] makes, stopped earlier, so the
/// last one is Home's own figure by construction and the picture can never
/// disagree with the number above it.
List<DayClose> monthTrail(SpendWiseViewModel viewModel, HomeFigures figures) {
  final held = {
    for (final debt in viewModel.uiDebts)
      if (debt.isHeld) debt.id,
  };
  final savings = savingsIn(viewModel, figures.currency);
  final inside = [
    for (final item in viewModel.transactions)
      if (!item.occurredAt.toLocal().isBefore(figures.from) &&
          item.occurredAt.toLocal().isBefore(figures.to))
        item,
  ];

  final trail = <DayClose>[];
  var day = figures.from;
  var received = 0, spent = 0;
  while (day.isBefore(figures.to)) {
    final next = DateTime(day.year, day.month, day.day + 1);
    final until = periodFigures(
      transactions: inside,
      from: figures.from,
      to: next,
      currency: figures.currency,
      heldDebtIds: held,
    );
    trail.add(
      DayClose(
        day: day,
        kept: until.kept,
        saved: savedInWindow(
          transactions: inside,
          savingsAccountIds: savings,
          from: figures.from,
          to: next,
          currency: figures.currency,
        ),
        exchanged: until.exchanged,
        received: until.received - received,
        spent: until.spent - spent,
      ),
    );
    received = until.received;
    spent = until.spent;
    day = next;
  }
  return trail;
}

/// The owner's money turned from one currency into another over the period, as
/// one sum each way with each other currency. A move with a side nobody has
/// given yet is no part of it.
List<({bool out, int minor, MoneyViewData other})> exchangesIn(
  SpendWiseViewModel viewModel,
  HomeFigures figures,
) {
  final sums = <(bool, String), (int, int)>{};
  for (final item in viewModel.transactions) {
    final between = item.between;
    final at = item.occurredAt.toLocal();
    if (between == null || at.isBefore(figures.from)) continue;
    if (!at.isBefore(figures.to)) continue;
    final out = between.from == figures.currency;
    if (!out && between.to != figures.currency) continue;
    final far = out ? between.to : between.from;
    final mine = item.figureIn(figures.currency), other = item.figureIn(far);
    if (item.uncounted || mine == null || other == null) continue;
    final (a, b) = sums[(out, far)] ?? (0, 0);
    sums[(out, far)] = (a + mine.minorUnits, b + other.minorUnits);
  }
  return [
    for (final MapEntry(key: (out, far), value: (minor, other)) in sums.entries)
      (out: out, minor: minor, other: MoneyViewData(other, currency: far)),
  ];
}

/// What kinds of loan money went out on: lent, or a borrowing handed back.
Set<DebtKind> loansIn(SpendWiseViewModel viewModel, HomeFigures figures) {
  final kinds = {for (final debt in viewModel.uiDebts) debt.id: debt.kind};
  return {
    for (final item in viewModel.transactions)
      if (item.kind == TransactionKind.expense &&
          item.countsIn(figures.currency) &&
          !item.occurredAt.toLocal().isBefore(figures.from) &&
          item.occurredAt.toLocal().isBefore(figures.to))
        ?kinds[item.debtId],
  };
}

/// How many days the period will have when it is over.
///
/// Only a calendar month and a payday cycle have an end to look forward to; a
/// rolling window is always already full.
int daysInPeriod(HomePeriod period, HomeFigures figures) {
  final elapsed = figures.to.difference(figures.from).inHours / 24;
  final from = figures.from;
  final end = switch (period.kind) {
    HomePeriodKind.calendarMonth => DateTime(from.year, from.month + 1),
    HomePeriodKind.dayRange when period.endDay <= 0 => DateTime(
      from.year,
      from.month + 1,
      from.day,
    ),
    HomePeriodKind.dayRange => DateTime(
      from.year,
      period.endDay >= period.startDay ? from.month : from.month + 1,
      period.endDay + 1,
    ),
    _ => figures.to,
  };
  final whole = end.difference(from).inHours / 24;
  return whole > elapsed ? whole.round() : elapsed.round();
}

/// "Tue 9 Dec".
String dayName(DateTime day) {
  const week = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const year = [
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
  ];
  return '${week[day.weekday - 1]} ${day.day} ${year[day.month - 1]}';
}
