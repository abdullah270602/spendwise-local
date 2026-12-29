import '../shell/spendwise_view_model.dart';

/// A name paid before, with where it usually went.
typedef KnownName = ({String name, String category, String? accountId});

/// How many letters are needed before anything is suggested.
const _enough = 2;

/// The names used before that [typed] could be the start of, the one used
/// most recently first.
///
/// The account is one that still exists and keeps [currency]: a figure already
/// typed in one currency must not turn into another because of a name. Moves,
/// loans and corrections of a balance are not somebody who was paid.
List<KnownName> knownNames(
  SpendWiseViewModel model,
  String typed, {
  required TransactionKind kind,
  required String currency,
}) {
  final wanted = _fold(typed);
  if (wanted.length < _enough || kind == TransactionKind.transfer) {
    return const [];
  }
  final found = <String, List<TransactionViewData>>{};
  for (final entry in model.transactions) {
    if (entry.kind != kind ||
        entry.isLoanMovement ||
        entry.category == 'Balance adjustment') {
      continue;
    }
    final name = _fold(entry.title);
    if (' $name'.contains(' $wanted')) (found[name] ??= []).add(entry);
  }
  final accounts = {
    for (final account in model.accounts)
      if (account.currency == currency) account.id,
  };
  final names = found.values.toList();
  for (final entries in names) {
    entries.sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
  }
  names.sort((a, b) => b.first.occurredAt.compareTo(a.first.occurredAt));
  return [
    for (final entries in names)
      (
        name: entries.first.title.trim(),
        category: _usual(entries.map((it) => it.category)) ?? 'Other',
        accountId: _usual(
          entries.map((it) => it.accountId).nonNulls.where(accounts.contains),
        ),
      ),
  ];
}

/// An entry that may be this same payment: the same amount, the same way,
/// within [days] of [at]. The nearest in time, where there are several.
TransactionViewData? alreadyThere(
  SpendWiseViewModel model, {
  required MoneyViewData amount,
  required TransactionKind kind,
  required DateTime at,
  required int days,
}) {
  Duration apart(TransactionViewData item) =>
      item.occurredAt.difference(at).abs();
  final same = model.transactions.where((item) {
    // Either half of a move reads as money out or money in.
    if (item.kind != kind &&
        item.kind != TransactionKind.transfer &&
        kind != TransactionKind.transfer) {
      return false;
    }
    final money = [item.amount, ?item.other];
    return apart(item) <= Duration(days: days) &&
        money.any(
          (it) =>
              it.currency == amount.currency &&
              it.minorUnits.abs() == amount.minorUnits.abs(),
        );
  }).toList()..sort((a, b) => apart(a).compareTo(apart(b)));
  return same.firstOrNull;
}

/// Whether [name] is the very one [typed], however it was capitalised.
bool isThatName(KnownName name, String typed) =>
    _fold(name.name) == _fold(typed);

String _fold(String text) =>
    text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// The commonest of [values], and the first of them where it is a draw.
T? _usual<T>(Iterable<T> values) {
  final counts = <T, int>{};
  for (final value in values) {
    counts[value] = (counts[value] ?? 0) + 1;
  }
  T? best;
  for (final MapEntry(:key, :value) in counts.entries) {
    if (best == null || value > counts[best]!) best = key;
  }
  return best;
}
