import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../widgets/shape_kit.dart';
import '../../accounts/accounts_shared.dart';
import '../../shell/spendwise_view_model.dart';
import 'card_pocket.dart';

/// Accounts as the cards in a wallet, largest at the back. Savings are in a
/// zipped pouch of another leather.
class AccountsWallet extends StatelessWidget {
  const AccountsWallet({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final figures = AccountsFigures(viewModel);
    return SafeArea(
      bottom: false,
      // Not a lazy list: a pocket scrolled away has to stay open.
      child: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: SpendWiseTheme.footer(context)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (figures.isEmpty)
              NoAccounts(viewModel: viewModel)
            else
              ..._wallet(figures),
            if (figures.removed case final account?)
              RemovedAccount(viewModel: viewModel, account: account),
          ],
        ),
      ),
    );
  }

  List<Widget> _wallet(AccountsFigures figures) {
    final AccountsFigures(:everyday, :savings, :held) = figures;
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    return [
      AccountsHeader(viewModel: viewModel),
      Padding(
        padding: side.copyWith(top: 20),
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
        Padding(
          padding: side.copyWith(top: 28),
          child: CardPocket(
            key: const ValueKey('everyday'),
            viewModel: viewModel,
            accounts: everyday,
          ),
        ),
      if (savings.isNotEmpty)
        Padding(
          padding: side.copyWith(top: 28),
          child: CardPocket(
            key: const ValueKey('savings'),
            viewModel: viewModel,
            accounts: savings,
            saved: figures.saved,
            // Alone, the figure at the top has already said it.
            named: everyday.isNotEmpty,
          ),
        ),
      Padding(
        padding: side.copyWith(top: 12),
        child: AccountsNotes(viewModel: viewModel),
      ),
    ];
  }
}
