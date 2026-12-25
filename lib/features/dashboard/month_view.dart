import 'package:flutter/foundation.dart';

import '../../core/debt_kind.dart';
import '../shell/spendwise_view_model.dart';
import 'home_savings.dart';
import 'month_trail.dart';

/// Everything counted from the start of the period to one evening of it.
typedef MonthSum = ({int received, int spent, int kept, int saved});

/// Everything the top of Home has to say.
@immutable
class MonthView {
  MonthView({
    required this.figures,
    required this.trail,
    required this.days,
    required this.style,
    required this.height,
    this.loans = const {},
    this.memory,
  });

  final HomeFigures figures;

  /// One evening per day so far; the last is [figures] itself.
  final List<DayClose> trail;

  /// Days the whole period has, including those still to come.
  final int days;
  final HomeSavingsStyle style;

  /// How tall the picture is.
  final double height;

  /// The debts money went out on: lent, or a borrowing handed back.
  final Set<DebtKind> loans;

  /// Whose month this is. A picture that comes back to the same one goes on
  /// from what it last showed.
  final Object? memory;

  /// Every evening, added up.
  late final List<MonthSum> evenings = () {
    var received = 0, spent = 0;
    return [
      for (final day in trail)
        (
          received: received += day.received,
          spent: spent += day.spent,
          kept: day.kept,
          saved: day.saved,
        ),
    ];
  }();

  /// How the period stands on [day], or now.
  MonthSum on(int? day) => day == null || day >= evenings.length
      ? (
          received: figures.received,
          spent: figures.spent,
          kept: figures.kept,
          saved: figures.saved,
        )
      : evenings[day];

  /// Saving taken out of the figure, and never by more than there was.
  int savingOf(MonthSum at) => style.setsSavingAside && at.saved > 0
      ? at.saved.clamp(0, at.kept < 0 ? 0 : at.kept)
      : 0;

  /// Gone out on a loan, which is neither left nor spent.
  int loanOf(MonthSum at) {
    final out = at.received - at.spent - at.kept;
    return out < 0 ? 0 : out;
  }

  int asideOf(MonthSum at) => savingOf(at) + loanOf(at);
  int leftOf(MonthSum at) => at.kept - savingOf(at);

  /// What the third place is called, or null when it is not needed. Named for
  /// the whole period, so it does not change under a finger.
  late final String? asideName = () {
    if (!hasShare) return null;
    final lending = evenings.any((at) => loanOf(at) > 0);
    final names = [
      if (evenings.any((at) => savingOf(at) > 0))
        lending || style.namesTheSaving ? 'saved' : 'set aside',
      if (lending) ...[
        if (loans.contains(DebtKind.lent) || loans.isEmpty) 'lent',
        if (loans.contains(DebtKind.borrowed)) 'paid back',
      ],
    ];
    if (names.isEmpty) return null;
    final name = names.length < 3
        ? names.join(' or ')
        : '${names[0]}, ${names[1]} or ${names[2]}';
    return name[0].toUpperCase() + name.substring(1);
  }();

  /// Whether anything has come in. Asked of the period, never of the day.
  bool get hasShare => figures.received > 0;
}
