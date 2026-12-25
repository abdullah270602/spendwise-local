import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../debts/debt_sheets.dart' as debt_sheets;
import '../shell/spendwise_view_model.dart';
import 'account_plates.dart';
import 'account_screen.dart';
import 'account_sheets.dart';

/// Accounts is what can be spent, and where it sits: every account a plate,
/// as large as its balance, seen from above.
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  /// The account whose plate is off the table, or null for all of them.
  String? _lifted;

  SpendWiseViewModel get viewModel => widget.viewModel;

  static int _sum(Iterable<AccountViewData> accounts) =>
      accounts.fold(0, (total, account) => total + account.balance.minorUnits);

  @override
  Widget build(BuildContext context) {
    // In the order the plates lie: largest first.
    final accounts = [...viewModel.accounts]
      ..sort((a, b) => b.balance.minorUnits.compareTo(a.balance.minorUnits));
    final removed = viewModel.uiLastDeletedAccount;
    // Cash does not count towards having set anything up: it arrives on its
    // own the moment setup finishes, and counting it would mean nobody is
    // ever told to add the bank the whole app reads from.
    final restful =
        accounts.isEmpty ||
        (removed == null && accounts.every((account) => account.isCash));

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.only(bottom: SpendWiseTheme.footer(context)),
        children: [
          if (restful)
            RestState(
              headline: 'No accounts yet.',
              detail:
                  'An account is what a bank alert gets attached to. Without '
                  'one, nothing SpendWise captures can reach a balance.',
              action: FilledButton(
                onPressed: () => addAccount(context, viewModel),
                child: const Text('Add your first account'),
              ),
            )
          else
            ..._table(context, accounts),
          if (removed != null) _removed(context, removed),
        ],
      ),
    );
  }

  List<Widget> _table(BuildContext context, List<AccountViewData> accounts) {
    final everyday = accounts.where((account) => account.isIncluded).toList();
    final savings = accounts.where((account) => !account.isIncluded).toList();
    // Money you are holding for somebody else sits in the bank looking
    // exactly like your own. It is the one thing a balance cannot tell you,
    // so it comes off the top -- a balance is not a permission to spend.
    // Only what landed in an everyday account. Somebody's funds paid
    // straight into savings were never part of this total, so subtracting
    // them from it showed the owner less of their own money than they had.
    final spendable = {for (final account in everyday) account.id};
    final held = viewModel.uiDebts
        .where(
          (item) =>
              item.isHeld &&
              !item.isSettled &&
              (item.accountId == null || spendable.contains(item.accountId)),
        )
        .fold<int>(0, (sum, item) => sum + item.outstanding.minorUnits);
    final available = _sum(everyday) - held;
    final lifted = accounts.where((item) => item.id == _lifted).firstOrNull;
    final largest = accounts.fold<int>(
      1,
      (best, account) => math.max(best, account.balance.minorUnits.abs()),
    );
    final undigited = accounts.where(lacksDigits).toList();
    final usable =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewPaddingOf(context).vertical -
        96;
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);

    // Headed only when there are two groups to tell apart: with one, the
    // figure at the top has already named it and totalled it.
    final headed = everyday.isNotEmpty && savings.isNotEmpty;
    List<Widget> group(
      String name,
      int total,
      List<AccountViewData> members,
    ) => [
      if (headed)
        Padding(
          padding: const EdgeInsets.only(top: 26, bottom: 4),
          child: Eyebrow(
            name,
            trailing: Text(formatBalance(total), style: SpendWiseType.eyebrow),
          ),
        ),
      for (final account in members)
        _AccountRow(
          key: ValueKey(account.id),
          account: account,
          share: account.balance.minorUnits.abs() / largest,
          quiet: lifted != null && lifted.id != account.id,
          onOpen: (row) => _open(row, account),
        ),
    ];

    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(
          SpendWiseTheme.gutter,
          10,
          SpendWiseTheme.gutter - 12,
          0,
        ),
        child: Row(
          children: [
            const Expanded(child: Text('Accounts', style: SpendWiseType.title)),
            IconButton(
              onPressed: () => addAccount(context, viewModel),
              tooltip: 'Add account',
              icon: Icon(
                Icons.add_rounded,
                size: 23,
                color: SpendWiseColors.dim,
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: side.copyWith(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Eyebrow(
              lifted?.name ??
                  (everyday.isEmpty ? 'Savings' : 'Available to spend'),
            ),
            const SizedBox(height: 4),
            BalanceFigure(
              lifted?.balance.minorUnits ??
                  (everyday.isEmpty ? _sum(savings) : available),
              brisk: lifted != null,
            ),
            if (held > 0) ...[
              const SizedBox(height: 4),
              // About the total, so it steps aside while one account speaks.
              AnimatedOpacity(
                opacity: lifted == null ? 1 : 0,
                duration: Motion.of(context, Motion.quick),
                child: Text(
                  'Without ${formatMinor(held)} held for someone else',
                  style: SpendWiseType.meta,
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 10),
      AccountPlates(
        accounts: accounts,
        height: (usable * .36).clamp(190.0, 290.0),
        lifted: _lifted,
        onLift: (id) => setState(() => _lifted = id),
      ),
      Padding(
        padding: side.copyWith(top: headed ? 0 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...group('Available', available, everyday),
            ...group('Savings', _sum(savings), savings),
            if (undigited.isNotEmpty) _warning(context, undigited),
            _Loans(viewModel: viewModel),
          ],
        ),
      ),
    ];
  }

  /// The plate comes up as the page opens out of its row, and goes back down
  /// when the page closes.
  Future<void> _open(BuildContext row, AccountViewData account) async {
    setState(() => _lifted = account.id);
    await Navigator.push(
      row,
      growRoute<void>(
        row,
        (_) => AccountScreen(viewModel: viewModel, account: account),
      ),
    );
    if (mounted) setState(() => _lifted = null);
  }

  /// One warning rather than one per row: an account with no last digits
  /// cannot be matched from an alert.
  Widget _warning(BuildContext context, List<AccountViewData> accounts) =>
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Pressable(
          onTap: () => editAccount(context, viewModel, accounts.first),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: accounts.length == 1
                        ? '${accounts.first.name} has no last digits saved. '
                        : '${accounts.length} accounts have no last digits '
                              'saved. ',
                    style: SpendWiseType.eyebrow.copyWith(
                      color: SpendWiseColors.warning,
                    ),
                  ),
                  TextSpan(
                    text:
                        'Alerts cannot be matched to '
                        '${accounts.length == 1 ? 'it' : 'them'} until they '
                        'are added.',
                    style: SpendWiseType.eyebrow,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  /// Outlives the undo in the snackbar, for whoever notices tomorrow.
  Widget _removed(BuildContext context, DeletedAccountViewData account) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(
          SpendWiseTheme.gutter,
          22,
          SpendWiseTheme.gutter - 12,
          0,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${account.name} was removed. Its entries are still in your '
                'ledger.',
                style: SpendWiseType.meta,
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => restoreAccount(
                ScaffoldMessenger.of(context),
                viewModel,
                account,
              ),
              style: TextButton.styleFrom(foregroundColor: SpendWiseColors.fg),
              child: const Text('Restore'),
            ),
          ],
        ),
      );
}

/// The one big number, with a minus when it has earned one.
class BalanceFigure extends StatelessWidget {
  const BalanceFigure(this.minor, {super.key, this.brisk = false});

  final int minor;
  final bool brisk;

  @override
  Widget build(BuildContext context) {
    final style = SpendWiseType.figure.copyWith(
      color: minor < 0 ? SpendWiseColors.spend : SpendWiseColors.fg,
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          if (minor < 0) Text('−', style: style),
          AnimatedMinor(
            minor,
            cents: false,
            duration: brisk ? Motion.base : const Duration(milliseconds: 800),
            style: style,
          ),
        ],
      ),
    );
  }
}

/// A figure at the end of a row, kept from crowding out the name when the
/// system font is large.
class RowFigure extends StatelessWidget {
  const RowFigure(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.sizeOf(context).width * .4,
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, style: SpendWiseType.rowStrong),
    ),
  );
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    super.key,
    required this.account,
    required this.share,
    required this.quiet,
    required this.onOpen,
  });

  final AccountViewData account;
  final double share;

  /// Another account is being looked at.
  final bool quiet;
  final ValueChanged<BuildContext> onOpen;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: quiet ? .4 : 1,
    duration: Motion.of(context, Motion.base),
    child: Pressable(
      onTap: () => onOpen(context),
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Disc(color: accountTone(account), share: share),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    account.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SpendWiseType.row,
                  ),
                  // "Cash, Cash" is one fact.
                  if (accountDetail(account) case final detail
                      when detail != account.name)
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SpendWiseType.meta,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            RowFigure(formatBalance(account.balance.minorUnits)),
          ],
        ),
      ),
    ),
  );
}

/// Lent money is still yours; borrowed money is not; held money never was.
/// None of the three sits in an account of its own, so the screen says so or
/// the total lies. One line each, opening onto the people behind it.
class _Loans extends StatefulWidget {
  const _Loans({required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<_Loans> createState() => _LoansState();
}

class _LoansState extends State<_Loans> {
  DebtKind? _open;

  @override
  Widget build(BuildContext context) {
    final debts = widget.viewModel.uiDebts.where((item) => !item.isSettled);
    final kinds = [
      for (final (kind, name) in const [
        (DebtKind.lent, 'Owed to you'),
        (DebtKind.borrowed, 'You owe'),
        (DebtKind.holding, 'Holding for someone'),
      ])
        if (debts.where((item) => item.kind == kind).toList() case final items
            when items.isNotEmpty)
          (kind, name, items),
    ];
    if (kinds.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        children: [
          for (final (kind, name, items) in kinds) ..._kind(kind, name, items),
        ],
      ),
    );
  }

  List<Widget> _kind(DebtKind kind, String name, List<DebtViewData> items) {
    final open = _open == kind;
    // One person needs no list: the line is theirs.
    final only = items.length == 1 ? items.single : null;
    return [
      Semantics(
        expanded: only == null ? open : null,
        child: _line(
          name: name,
          detail: only == null
              ? '${items.length} open'
              : [only.counterparty, ?_progress(only)].join(' · '),
          minor: items.fold(
            0,
            (sum, item) => sum + item.outstanding.minorUnits,
          ),
          onTap: only == null
              ? () => setState(() => _open = open ? null : kind)
              : () => _show(only),
        ),
      ),
      if (only == null)
        AnimatedSize(
          duration: Motion.of(context, Motion.base),
          curve: Motion.curve,
          alignment: Alignment.topCenter,
          child: open
              ? Padding(
                  padding: const EdgeInsets.only(left: 20, bottom: 8),
                  child: Column(
                    children: [
                      for (final item in items)
                        _line(
                          name: item.counterparty,
                          detail: _progress(item),
                          minor: item.outstanding.minorUnits,
                          onTap: () => _show(item),
                        ),
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
    ];
  }

  void _show(DebtViewData debt) =>
      debt_sheets.openDebt(context, viewModel: widget.viewModel, debt: debt);

  static String? _progress(DebtViewData debt) => debt.isPartlyPaid
      ? '${formatAmount(debt.settled, cents: false)} of '
            '${formatAmount(debt.principal, cents: false)} back'
      : null;

  Widget _line({
    required String name,
    required String? detail,
    required int minor,
    required VoidCallback onTap,
  }) => Pressable(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: SpendWiseType.row),
                  if (detail != null) Text(detail, style: SpendWiseType.meta),
                ],
              ),
            ),
            const SizedBox(width: 12),
            RowFigure(formatMinor(minor, cents: false)),
          ],
        ),
      ),
    ),
  );
}
