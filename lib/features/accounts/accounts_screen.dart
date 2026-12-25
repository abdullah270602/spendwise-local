import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'account_plates.dart';
import 'account_screen.dart';
import 'account_sheets.dart';
import 'accounts_shared.dart';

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

  @override
  Widget build(BuildContext context) {
    final figures = AccountsFigures(viewModel);
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.only(bottom: SpendWiseTheme.footer(context)),
        children: [
          if (figures.isEmpty)
            NoAccounts(viewModel: viewModel)
          else
            ..._table(context, figures),
          if (figures.removed case final account?)
            RemovedAccount(viewModel: viewModel, account: account),
        ],
      ),
    );
  }

  List<Widget> _table(BuildContext context, AccountsFigures figures) {
    final AccountsFigures(:accounts, :everyday, :savings, :held, :available) =
        figures;
    final lifted = accounts.where((item) => item.id == _lifted).firstOrNull;
    final largest = accounts.fold<int>(
      1,
      (best, account) => math.max(best, account.balance.minorUnits.abs()),
    );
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
      AccountsHeader(viewModel: viewModel),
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
                  (everyday.isEmpty ? figures.saved : available),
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
            ...group('Savings', figures.saved, savings),
            AccountsNotes(viewModel: viewModel),
          ],
        ),
      ),
    ];
  }

  /// The plate comes up as the page opens out of its row, and goes back down
  /// when the page closes.
  Future<void> _open(BuildContext row, AccountViewData account) async {
    setState(() => _lifted = account.id);
    await openAccount(row, viewModel, account);
    if (mounted) setState(() => _lifted = null);
  }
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
