import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../app/category_tones.dart';
import '../../../app/theme.dart';
import '../../dashboard/home_savings.dart';
import '../../shell/spendwise_view_model.dart';
import '../month_view.dart';

enum FlowKind { spending, rest, loans, saving }

/// Somewhere the money went, and how much had gone there by each evening.
class Destination {
  Destination(this.kind, this.name, this.tone, this.by, {String? mark})
    : mark = mark ?? name;

  final FlowKind kind;
  final String name;

  /// The category whose mark it goes by.
  final String mark;
  final Color tone;
  final List<int> by;

  /// The colour its band turns: what became of the money, not where it went.
  Color get glaze => switch (kind) {
    FlowKind.spending || FlowKind.rest => SpendWiseColors.spend,
    FlowKind.loans => SpendWiseColors.dim,
    FlowKind.saving => SpendWiseColors.mine,
  };
}

/// The month as what came in and everywhere it went, evening by evening. The
/// spending in it always adds up to what [MonthView] says was spent.
class FlowMoney {
  FlowMoney(MonthView view, {int named = 4}) {
    final MonthView(:viewModel, :figures, :trail, :style) = view;
    final days = trail.length;
    var came = 0, spent = 0;
    final loans = <int>[];
    for (final day in trail) {
      came += day.received;
      spent += day.spent;
      received.add(came);
      // Whatever is neither kept nor spent went out on a loan.
      loans.add(math.max(0, came - spent - day.kept));
      final saved = day.saved.clamp(0, math.max(0, day.kept)).toInt();
      aside.add(style.setsSavingAside ? saved : 0);
      this.saved.add(style == HomeSavingsStyle.divided ? saved : 0);
    }
    if (days == 0) return;

    final categories = <String, List<int>>{};
    final lent = <DebtKind>{};
    final debts = {for (final debt in viewModel.uiDebts) debt.id: debt.kind};
    for (final entry in viewModel.transactions) {
      final at = entry.occurredAt.toLocal();
      if (entry.kind != TransactionKind.expense ||
          at.isBefore(figures.from) ||
          !at.isBefore(figures.to)) {
        continue;
      }
      if (entry.debtId != null) {
        if (debts[entry.debtId] case final kind?
            when kind != DebtKind.holding) {
          lent.add(kind);
        }
        continue;
      }
      final on = trail.lastIndexWhere((day) => !at.isBefore(day.day));
      if (on < 0) continue;
      final by = categories.putIfAbsent(
        entry.category,
        () => List.filled(days, 0),
      );
      final amount = entry.amount.minorUnits.abs();
      for (var i = on; i < days; i++) {
        by[i] += amount;
      }
    }

    // Money lent and money saved are not spending, so they are never folded
    // into the rest of it.
    if (loans.any((minor) => minor > 0)) named--;
    if (aside.any((minor) => minor > 0)) named--;
    final sorted = categories.entries.where((e) => e.value.last > 0).toList()
      ..sort((a, b) => b.value.last.compareTo(a.value.last));
    named = math.max(1, named);
    // Folding one alone would hide its name and save nothing.
    final fold = sorted.length > named + 1 ? named : sorted.length;
    final tones = viewModel.tonesFor([
      ...sorted.map((e) => e.key),
      DebtKind.lent.categoryName,
      DebtKind.borrowed.categoryName,
    ]);
    for (final MapEntry(:key, :value) in sorted.take(fold)) {
      to.add(Destination(FlowKind.spending, key, tones.of(key), value));
    }
    if (fold < sorted.length) {
      to.add(
        Destination(FlowKind.rest, 'Other', SpendWiseColors.dim, [
          for (var i = 0; i < days; i++)
            sorted.skip(fold).fold(0, (sum, e) => sum + e.value[i]),
        ]),
      );
    }
    spending = to.length;
    if (loans.any((minor) => minor > 0)) {
      final kind = lent.length == 1 ? lent.single : DebtKind.lent;
      to.add(
        Destination(
          FlowKind.loans,
          lent.length > 1
              ? 'Lent and repaid'
              : kind == DebtKind.borrowed
              ? 'Paid back'
              : kind.categoryName,
          tones.of(kind.categoryName),
          loans,
          mark: kind.categoryName,
        ),
      );
    }
    if (aside.any((minor) => minor > 0)) {
      to.add(
        Destination(FlowKind.saving, 'Saved', SpendWiseColors.mine, aside),
      );
    }
    for (var i = 0; i < days; i++) {
      final out = to.fold(0, (sum, place) => sum + place.by[i]);
      overdrawn |= out > received[i];
      most = math.max(most, math.max(received[i], out));
    }
  }

  /// Running totals, one for each evening.
  final received = <int>[];
  final aside = <int>[];

  /// Savings that are still counted in what is left.
  final saved = <int>[];

  final to = <Destination>[];

  /// How many of [to] are spending. They come first.
  int spending = 0;

  /// Whether more had ever gone than had come.
  bool overdrawn = false;

  /// The most that ever came in or went out: the width of the whole.
  int most = 1;
}
