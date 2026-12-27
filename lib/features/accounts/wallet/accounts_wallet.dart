import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme.dart';
import '../../../widgets/shape_kit.dart';
import '../../shell/spendwise_view_model.dart';
import '../account_sheets.dart';
import '../accounts_shared.dart';
import 'account_face.dart';
import 'card_pocket.dart';
import 'tuck_button.dart';

/// Accounts as what is in a wallet: banknotes at the back, then the cards,
/// largest first. Savings are in a zipped pouch of another leather.
class AccountsWallet extends StatefulWidget {
  const AccountsWallet({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<AccountsWallet> createState() => _AccountsWalletState();
}

class _AccountsWalletState extends State<AccountsWallet> {
  final _everyday = ValueNotifier<double>(0);

  SpendWiseViewModel get viewModel => widget.viewModel;

  /// The cards pushed down until they say nothing. Kept, because whoever does
  /// that on a bus means them to stay down.
  static const _key = 'wallet_tucked';
  late bool _tucked = viewModel.uiViewPreference(_key) == 'on';

  void _tuck(bool tucked) {
    HapticFeedback.lightImpact();
    setState(() => _tucked = tucked);
    viewModel.uiSetViewPreference(_key, tucked ? 'on' : 'off');
  }

  @override
  void dispose() {
    _everyday.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final figures = AccountsFigures(viewModel);
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        // Not a lazy list: a pocket scrolled away has to stay open.
        builder: (context, page) => SingleChildScrollView(
          padding: EdgeInsets.only(bottom: SpendWiseTheme.footer(context)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (figures.isEmpty)
                NoAccounts(viewModel: viewModel)
              else
                ..._wallet(context, figures, page.maxHeight),
              if (figures.removed case final account?)
                RemovedAccount(viewModel: viewModel, account: account),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _wallet(
    BuildContext context,
    AccountsFigures figures,
    double page,
  ) {
    final AccountsFigures(:everyday, :savings, :held) = figures;
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    final both = everyday.isNotEmpty && savings.isNotEmpty;
    // Everything here but the strips is of one height, so they take up what is
    // left: the leather is in sight, and the first of the savings under it.
    final rest = page - 158 - 106 - SpendWiseTheme.footer(context) + 20;
    final strip = (rest - (both ? 146 : 0)) / everyday.length.clamp(1, 99);
    final width = MediaQuery.sizeOf(context).width - side.horizontal - 28;
    final each = faceHeight(context, width) + 14;
    final few = !both && figures.accounts.length * each <= rest;
    return [
      AccountsHeader(
        viewModel: viewModel,
        action: TuckButton(tucked: _tucked, onPressed: () => _tuck(!_tucked)),
      ),
      Padding(
        padding: side.copyWith(top: 16),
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
          padding: side.copyWith(top: 24),
          child: CardPocket(
            key: const ValueKey('everyday'),
            height: _everyday,
            viewModel: viewModel,
            strip: strip.clamp(50, 62),
            startsOut: few,
            tucked: _tucked,
            onUntuck: () => _tuck(false),
            accounts: [
              ...everyday.where((account) => account.isCash),
              ...everyday.where((account) => !account.isCash),
            ],
          ),
        ),
      if (savings.isNotEmpty) ...[
        // Alone, the figure at the top has already said it.
        if (both)
          Padding(
            padding: side.copyWith(top: 26),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                const Expanded(child: Eyebrow('Savings')),
                RowFigure(formatBalance(figures.saved)),
              ],
            ),
          ),
        Padding(
          padding: side.copyWith(top: both ? 14 : 24),
          child: CardPocket(
            key: const ValueKey('savings'),
            under: _everyday,
            viewModel: viewModel,
            strip: 52,
            startsOut: few,
            tucked: _tucked,
            onUntuck: () => _tuck(false),
            accounts: savings,
            savings: true,
          ),
        ),
      ],
      Padding(
        padding: side.copyWith(top: 12),
        child: AccountsNotes(viewModel: viewModel),
      ),
    ];
  }
}
