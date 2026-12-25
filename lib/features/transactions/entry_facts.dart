import 'package:flutter/material.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'entry_parts.dart';

/// What is on file about an entry, each fact the control that changes it.
///
/// The balance either side sits under the account it belongs to, so the
/// account is named once and in the place somebody would check it against a
/// bank statement.
class EntryFacts extends StatelessWidget {
  const EntryFacts({
    super.key,
    required this.entry,
    required this.accounts,
    required this.kind,
    required this.showsCategory,
    required this.filesItself,
    required this.onKind,
    required this.onCategory,
    required this.onFilesItself,
    required this.onAccount,
  });

  final TransactionViewData entry;
  final List<AccountViewData> accounts;

  /// The word for what this was: its kind, or the loan story it is part of.
  final String kind;

  /// Not on a transfer, whose category only repeats the kind, nor on a loan,
  /// whose category is the kind.
  final bool showsCategory;

  /// Whether this payee's future payments file themselves. Null when nobody
  /// has asked and there is nothing to report.
  final bool? filesItself;

  final VoidCallback? onKind;
  final VoidCallback onCategory;
  final ValueChanged<bool> onFilesItself;
  final void Function({required bool destination}) onAccount;

  @override
  Widget build(BuildContext context) {
    final transfer = entry.kind == TransactionKind.transfer;
    final from = legOf(entry, accounts);
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 6, 14, 6),
      child: Column(
        children: [
          _Fact(
            label: 'Kind',
            value: kind,
            hint: 'Change what this was',
            onTap: onKind,
          ),
          if (showsCategory)
            _Fact(
              label: 'Category',
              value: entry.category.isEmpty ? 'Not filed' : entry.category,
              hint: 'Choose another category',
              onTap: onCategory,
            ),
          Reveal(
            child: showsCategory && filesItself != null
                ? _FilesItself(value: filesItself!, onChanged: onFilesItself)
                : null,
          ),
          _Fact(
            label: transfer ? 'From' : 'Account',
            value: from.name ?? 'No account',
            hint: 'Choose another account',
            onTap: () => onAccount(destination: false),
          ),
          if (from.change case final change?) _Balance(change),
          if (transfer) ...[
            Builder(
              builder: (context) {
                final to = legOf(entry, accounts, destination: true);
                return Column(
                  children: [
                    _Fact(
                      label: 'To',
                      value: to.name ?? 'No account',
                      hint: 'Choose another account',
                      onTap: () => onAccount(destination: true),
                    ),
                    if (to.change case final change?) _Balance(change),
                  ],
                );
              },
            ),
          ],
          // An alert that matched no account has no balance to have moved.
          // Saying so is the difference between nothing to show and something
          // that failed to draw.
          if (entry.balances.isEmpty && from.name == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12, right: 4),
              child: Text(
                transfer
                    ? 'It reached no account, so no balance moved.'
                    : 'It reached no account, so no balance moved. It still '
                          'counts in the month.',
                style: SpendWiseType.meta,
              ),
            ),
        ],
      ),
    );
  }
}

/// One side of an entry: what the account is called, and what it held.
({String? name, AccountBalanceChange? change}) legOf(
  TransactionViewData entry,
  List<AccountViewData> accounts, {
  bool destination = false,
}) {
  final id = destination ? entry.toAccountId : entry.accountId;
  final change = entry.balances
      .where(
        (item) => id != null
            ? item.accountId == id
            : destination && item.accountId != entry.accountId,
      )
      .firstOrNull;
  final name =
      accounts.where((item) => item.id == id).firstOrNull?.name ??
      change?.accountName;
  if (name != null) return (name: name, change: change);
  // An account since removed is still named by the entry itself.
  final kept = entry.kind == TransactionKind.transfer || id == null
      ? ''
      : entry.accountName;
  return (name: kept.isEmpty ? null : kept, change: change);
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.label,
    required this.value,
    required this.hint,
    required this.onTap,
  });

  final String label, value, hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => _Line(
    label: label,
    child: Changeable(
      label: hint,
      onTap: onTap,
      alignment: Alignment.centerRight,
      child: Padding(
        // The mark beside a value ends short of its own box; a value without
        // one is brought in to the same edge.
        padding: EdgeInsets.only(right: onTap == null ? 4 : 0),
        child: TurningText(
          value,
          style: SpendWiseType.row,
          alignment: Alignment.centerRight,
        ),
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(label, style: SpendWiseType.eyebrow),
      const SizedBox(width: 16),
      Expanded(
        child: Align(alignment: Alignment.centerRight, child: child),
      ),
    ],
  );
}

/// The standing rule, under the category it is about. It reports what is true
/// of this payee, so turning it off is also how a rule is forgotten.
class _FilesItself extends StatelessWidget {
  const _FilesItself({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      children: [
        Expanded(
          child: Text(
            'Always file this payee here',
            style: SpendWiseType.eyebrow,
          ),
        ),
        const SizedBox(width: 12),
        Switch(value: value, onChanged: onChanged),
      ],
    ),
  );
}

/// What the account held before this entry and after it: the one figure here
/// that can be held against a bank statement.
class _Balance extends StatelessWidget {
  const _Balance(this.change);

  final AccountBalanceChange change;

  @override
  Widget build(BuildContext context) {
    // If either figure needs paisa both show them, or they stop lining up as
    // the same kind of number.
    final cents =
        (change.beforeMinor % 100 != 0) || change.afterMinor % 100 != 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, right: 4),
      child: Semantics(
        label:
            'Balance before ${balanceFigure(change.beforeMinor, cents: cents)}, '
            'after ${balanceFigure(change.afterMinor, cents: cents)}',
        excludeSemantics: true,
        child: _Line(
          label: 'Balance',
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                _figure(
                  context,
                  change.beforeMinor,
                  cents,
                  SpendWiseColors.dim,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    size: 14,
                    color: SpendWiseColors.dim,
                  ),
                ),
                _figure(context, change.afterMinor, cents, SpendWiseColors.fg),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _figure(BuildContext context, int minor, bool cents, Color color) =>
      TweenAnimationBuilder<int>(
        tween: IntTween(end: minor),
        duration: Motion.of(context, Motion.slow),
        curve: Motion.curve,
        builder: (context, value, _) => Text(
          balanceFigure(value, cents: cents),
          style: SpendWiseType.rowStrong.copyWith(fontSize: 14, color: color),
        ),
      );
}

/// A balance, which unlike an amount can be below nothing and has to say so.
String balanceFigure(int minor, {required bool cents}) {
  final sign = minor < 0 ? '−' : '';
  final whole = formatMinor(minor.abs() ~/ 100 * 100, cents: false);
  if (!cents) return '$sign$whole';
  return '$sign$whole.${(minor.abs() % 100).toString().padLeft(2, '0')}';
}
