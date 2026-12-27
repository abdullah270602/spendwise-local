import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../../app/currencies.dart';
import '../../../app/money_words.dart';
import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../widgets/shape_kit.dart';
import '../../shell/spendwise_view_model.dart';
import '../account_sheets.dart';
import '../accounts_shared.dart';
import 'account_face.dart';
import 'account_totals.dart';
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
  final _page = ScrollController();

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

  /// Shows one currency's cards alone, or all of them again.
  void _choose(String? currency) {
    HapticFeedback.selectionClick();
    setState(
      () => currency == null
          ? Chosen.showAll(viewModel)
          : Chosen.of(viewModel).choose(currency),
    );
    if (_page.hasClients && _page.offset > 0) {
      Motion.reduced(context)
          ? _page.jumpTo(0)
          : _page.animateTo(0, duration: Motion.slow, curve: Motion.curve);
    }
    final cards = AccountsFigures(viewModel, currency: currency).accounts;
    SemanticsService.sendAnnouncement(
      View.of(context),
      'Showing ${currency == null ? 'all currencies' : currencyWord(currency)}, '
      '${cards.length} ${cards.length == 1 ? 'card' : 'cards'}',
      Directionality.of(context),
    );
  }

  /// How much of a card shows when there are this many of them.
  static double _strip(int cards) => switch (cards) {
    <= 4 => 62,
    5 => 56,
    6 => 50,
    _ => 48,
  };

  @override
  void dispose() {
    _everyday.dispose();
    _page.dispose();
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
          controller: _page,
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
    final several = viewModel.keepsManyCurrencies;
    final chosen = Chosen.of(viewModel);
    final only = several ? chosen.only : null;
    bool shows(AccountViewData item) => only == null || item.currency == only;
    final up = everyday.where(shows).length;
    final saved = savings.where(shows).length;
    final both = up > 0 && saved > 0;
    // Everything here but the strips is of one height, so they take up what is
    // left: the leather is in sight, and the first of the savings under it.
    final rest = page - 158 - 106 - SpendWiseTheme.footer(context) + 20;
    final strip = (rest - (both ? 146 : 0)) / up.clamp(1, 99);
    final width = MediaQuery.sizeOf(context).width - side.horizontal - 28;
    final each = faceHeight(context, width) + 14;
    final few = !both && (up + saved) * each <= rest;
    final pocket = Padding(
      // A total takes as much more to touch as is left out here.
      padding: side.copyWith(top: several ? 9 : 24),
      child: CardPocket(
        key: const ValueKey('everyday'),
        height: _everyday,
        viewModel: viewModel,
        only: only,
        strip: several ? _strip(up) : strip.clamp(50, 62),
        startsOut: few,
        tucked: _tucked,
        onUntuck: () => _tuck(false),
        accounts: [
          ...everyday.where((account) => account.isCash),
          ...everyday.where((account) => !account.isCash),
        ],
      ),
    );
    final pouch = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Alone, the figure at the top has already said it.
        if (both || several && everyday.isNotEmpty)
          Folding(
            open: both,
            child: Padding(
              padding: side.copyWith(top: 26),
              child: several
                  ? SavedTotals(viewModel: viewModel, only: only)
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        const Expanded(child: Eyebrow('Savings')),
                        RowFigure(formatBalance(figures.saved)),
                      ],
                    ),
            ),
          ),
        Padding(
          padding: side.copyWith(top: both ? 14 : (several ? 9 : 24)),
          child: CardPocket(
            key: const ValueKey('savings'),
            under: _everyday,
            viewModel: viewModel,
            only: only,
            strip: 52,
            startsOut: few,
            tucked: _tucked,
            onUntuck: () => _tuck(false),
            accounts: savings,
            savings: true,
          ),
        ),
      ],
    );
    return [
      AccountsHeader(
        viewModel: viewModel,
        currency: only,
        action: TuckButton(tucked: _tucked, onPressed: () => _tuck(!_tucked)),
      ),
      Padding(
        padding: side.copyWith(top: several ? 0 : 16),
        child: several
            ? AccountTotals(
                viewModel: viewModel,
                chosen: chosen,
                onChoose: _choose,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Eyebrow(everyday.isEmpty ? 'Savings' : 'Available to spend'),
                  const SizedBox(height: 4),
                  BalanceFigure(
                    everyday.isEmpty ? figures.saved : figures.available,
                  ),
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
      if (everyday.isNotEmpty) Folding(open: up > 0, child: pocket),
      if (savings.isNotEmpty) Folding(open: saved > 0, child: pouch),
      Padding(
        padding: side.copyWith(top: 12),
        child: AccountsNotes(viewModel: viewModel, only: only),
      ),
    ];
  }
}
