import 'dart:async';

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
import 'account_totals.dart';
import 'card_pocket.dart';
import 'leather.dart';
import 'take_out_button.dart';

/// Accounts as what is in a wallet: banknotes at the back, then the cards,
/// largest first. Savings are in a wallet of their own, of another leather.
class AccountsWallet extends StatefulWidget {
  const AccountsWallet({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<AccountsWallet> createState() => _AccountsWalletState();
}

class _AccountsWalletState extends State<AccountsWallet>
    with SingleTickerProviderStateMixin {
  late final _clock = WalletClock(this, onRest: _rest);
  final _page = ScrollController();

  SpendWiseViewModel get viewModel => widget.viewModel;

  /// The wallets that are closed, by the preference that keeps each: whoever
  /// closes one on a bus means it to stay closed. The first was named for
  /// cards that were tucked in, and still answers for a pouch never touched.
  static const _wallet = 'wallet_tucked', _pouch = 'pouch_closed';
  late final _closed = {
    if (viewModel.uiViewPreference(_wallet) == 'on') _wallet,
    if ((viewModel.uiViewPreference(_pouch) ??
            viewModel.uiViewPreference(_wallet)) ==
        'on')
      _pouch,
  };

  /// Those with their cards laid out.
  final _out = <String>{};

  /// Said when either of those has changed. Only the wallets and the button that
  /// empties them listen: drawing the whole page again was most of the frame a
  /// tap has to answer in.
  final _turned = ValueNotifier<int>(0);

  void _close(String which, bool closed) {
    if (closed == _closed.contains(which)) return;
    closed ? _closed.add(which) : _closed.remove(which);
    _unkept = true;
    if (Motion.reduced(context)) _keep();
  }

  /// Writing it down takes the disk, which may hold up neither the wallet's
  /// first frames nor its last. So it is done after the one it stops in, and
  /// nobody else is told: what the wallets draw they know already.
  bool _unkept = false;

  /// An app being closed draws no more frames, so it is written there and then.
  late final AppLifecycleListener _leaving;

  @override
  void initState() {
    super.initState();
    _leaving = AppLifecycleListener(onInactive: _keep);
  }

  void _keep() {
    if (!_unkept) return;
    _unkept = false;
    // Both, as an older choice covered both and must not follow this one.
    for (final which in [_wallet, _pouch]) {
      viewModel.uiKeepViewPreference(
        which,
        _closed.contains(which) ? 'on' : 'off',
      );
    }
  }

  /// The leather was touched. Closing it puts its cards back on the way.
  void _toggle(String which) {
    _out.remove(which);
    _close(which, !_closed.contains(which));
    _turn();
  }

  /// Between a tap and the frame that answers it the wallets have not heard of
  /// it, and being still says nothing.
  bool _unheard = false;

  void _turn() {
    _turned.value++;
    _unheard = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _unheard = false);
  }

  void _rest() {
    if (_unheard || !_unkept) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _keep();
    });
  }

  /// Nobody has closed or opened a wallet yet. [_keep] is what ends it.
  bool get _untouched =>
      !_unkept &&
      viewModel.uiViewPreference(_wallet) == null &&
      viewModel.uiViewPreference(_pouch) == null;

  void _takeOut(List<String> from) {
    HapticFeedback.selectionClick();
    if (from.any(_out.contains)) {
      _out.clear();
    } else {
      for (final which in from) {
        _close(which, false);
        _out.add(which);
      }
    }
    _turn();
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
    // Left while it was still moving.
    scheduleMicrotask(_keep);
    _leaving.dispose();
    _clock.dispose();
    _turned.dispose();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Leather.wear(viewModel);
    final figures = AccountsFigures(viewModel);
    return SafeArea(
      bottom: false,
      // Not a lazy list: a wallet scrolled away has to stay as it was.
      child: NotificationListener<ScrollStartNotification>(
        onNotification: (start) {
          if (start.dragDetails != null) _clock.letGo();
          return false;
        },
        child: SingleChildScrollView(
          controller: _page,
          padding: EdgeInsets.only(bottom: SpendWiseTheme.footer(context)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (figures.isEmpty)
                NoAccounts(viewModel: viewModel)
              else
                ..._wallets(context, figures),
              if (figures.removed case final account?)
                RemovedAccount(viewModel: viewModel, account: account),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _wallets(BuildContext context, AccountsFigures figures) {
    final AccountsFigures(:everyday, :savings, :held) = figures;
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    final several = viewModel.keepsManyCurrencies;
    final chosen = Chosen.of(viewModel);
    final only = several ? chosen.only : null;
    bool shows(AccountViewData item) => only == null || item.currency == only;
    final up = everyday.where(shows).length;
    final saved = savings.where(shows).length;
    final both = up > 0 && saved > 0;
    final seen = [if (up > 0) _wallet, if (saved > 0) _pouch];
    final purse = [
      ...everyday.where((account) => account.isCash),
      ...everyday.where((account) => !account.isCash),
    ];
    final pocket = Padding(
      // A total takes as much more to touch as is left out here.
      padding: side.copyWith(top: several ? 9 : 24),
      child: ListenableBuilder(
        listenable: _turned,
        builder: (_, _) => CardPocket(
          key: const ValueKey('everyday'),
          clock: _clock,
          viewModel: viewModel,
          only: only,
          strip: _strip(up),
          closed: _closed.contains(_wallet),
          out: _out.contains(_wallet),
          onToggle: () => _toggle(_wallet),
          hints: up > 0 && _untouched,
          accounts: purse,
        ),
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
          child: ListenableBuilder(
            listenable: _turned,
            builder: (_, _) => CardPocket(
              key: const ValueKey('savings'),
              clock: _clock,
              viewModel: viewModel,
              only: only,
              strip: 52,
              closed: _closed.contains(_pouch),
              out: _out.contains(_pouch),
              onToggle: () => _toggle(_pouch),
              hints: up == 0 && saved > 0 && _untouched,
              accounts: savings,
              savings: true,
            ),
          ),
        ),
      ],
    );
    return [
      AccountsHeader(
        viewModel: viewModel,
        currency: only,
        action: ListenableBuilder(
          listenable: _turned,
          builder: (_, _) => TakeOutButton(
            out: seen.any(_out.contains),
            cards: up + saved,
            onPressed: () => _takeOut(seen),
          ),
        ),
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
