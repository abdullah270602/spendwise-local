import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../widgets/shape_kit.dart';
import '../../accounts/account_sheets.dart';
import '../../accounts/accounts_shared.dart';
import '../../shell/spendwise_view_model.dart';
import 'account_deck.dart';

/// Accounts as two decks of cards, one to spend and one put away. Each card
/// wears its bank's own icon and shows as much of itself as there is money in
/// it.
class AccountsDeck extends StatelessWidget {
  const AccountsDeck({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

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
            ..._decks(figures),
          if (figures.removed case final account?)
            RemovedAccount(viewModel: viewModel, account: account),
        ],
      ),
    );
  }

  List<Widget> _decks(AccountsFigures figures) {
    final AccountsFigures(:accounts, :everyday, :savings, :held) = figures;
    // One scale for both decks, or the two could not be compared.
    final whole = accounts.fold<int>(
      0,
      (sum, account) => sum + math.max(0, account.balance.minorUnits),
    );
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    return [
      AccountsHeader(viewModel: viewModel),
      Padding(
        padding: side.copyWith(top: 20, bottom: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Eyebrow(everyday.isEmpty ? 'Savings' : 'Available to spend'),
            const SizedBox(height: 4),
            BalanceFigure(everyday.isEmpty ? figures.saved : figures.available),
            if (held > 0) ...[
              const SizedBox(height: 4),
              Text(
                'Without ${formatMinor(held)} held for someone else',
                style: SpendWiseType.meta,
              ),
            ],
          ],
        ),
      ),
      if (everyday.isNotEmpty)
        AccountDeck(viewModel: viewModel, accounts: everyday, whole: whole),
      if (everyday.isNotEmpty && savings.isNotEmpty)
        Padding(
          padding: side.copyWith(top: 34, bottom: 12),
          child: Eyebrow(
            'Savings',
            trailing: Text(
              formatBalance(figures.saved),
              style: SpendWiseType.eyebrow,
            ),
          ),
        ),
      if (savings.isNotEmpty)
        AccountDeck(viewModel: viewModel, accounts: savings, whole: whole),
      Padding(
        padding: side.copyWith(top: 10),
        child: AccountsNotes(viewModel: viewModel),
      ),
    ];
  }
}
