import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/currencies.dart';
import '../../app/category_tones.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/money_figure.dart';
import '../../widgets/shape_kit.dart';
import '../../widgets/waiting_line.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_parts.dart';
import '../transactions/entry_row.dart';
import '../transactions/ledger_screen.dart' show openWaiting;
import 'account_mark.dart';
import 'account_sheets.dart';
import 'wallet/account_face.dart';

/// What a card is called while it goes from the wallet to its page.
Object accountCardTag(String id) => ('account card', id);

/// Picked up, carried, set down.
const cardTravel = Cubic(.3, .1, .1, 1);

/// The strip of a card at the head of its page.
const accountPageStrip = 58.0;

/// The page comes up under the card on its way to the head of it.
Route<void> accountRoute(
  BuildContext context,
  SpendWiseViewModel viewModel,
  AccountViewData account,
) {
  final duration = Motion.of(context, Motion.slow);
  return PageRouteBuilder<void>(
    transitionDuration: duration,
    reverseTransitionDuration: duration * .85,
    pageBuilder: (_, _, _) =>
        AccountScreen(viewModel: viewModel, account: account),
    // The wallet goes before the page comes: two screens of words laid over
    // one another is neither.
    transitionsBuilder: (context, animation, _, page) => FadeTransition(
      opacity: CurveTween(curve: const Interval(0, .45)).animate(animation),
      child: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: FadeTransition(
          opacity: CurveTween(curve: const Interval(.4, .85))
              .animate(animation),
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, .03),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: animation, curve: cardTravel)),
            child: page,
          ),
        ),
      ),
    ),
  );
}

/// What one entry did to one account: the rule the balance itself is made by.
int _effect(TransactionViewData item, AccountViewData keeper) {
  final account = keeper.id;
  final amount = item.figureIn(keeper.currency)?.minorUnits ?? 0;
  return switch (item.kind) {
    TransactionKind.income => item.accountId == account ? amount : 0,
    TransactionKind.expense => item.accountId == account ? -amount : 0,
    TransactionKind.transfer =>
      (item.toAccountId == account ? amount : 0) -
          (item.accountId == account ? amount : 0),
  };
}

/// One account: what it holds, how this month moved it, and its settings.
class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.viewModel,
    required this.account,
  });

  final SpendWiseViewModel viewModel;

  /// As it was when the page opened; the page reads the live one back.
  final AccountViewData account;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  static const _few = 5;
  bool _all = false;
  final _scroll = ScrollController();

  SpendWiseViewModel get viewModel => widget.viewModel;
  AccountViewData get _live =>
      viewModel.accounts
          .where((item) => item.id == widget.account.id)
          .firstOrNull ??
      widget.account;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      // Once the card has gone up the page, the bar says whose page it is.
      title: ListenableBuilder(
        listenable: Listenable.merge([_scroll, viewModel]),
        builder: (context, _) {
          final gone = _scroll.hasClients
              ? ((_scroll.offset - 60) / 60).clamp(0.0, 1.0)
              : 0.0;
          return gone == 0
              ? const SizedBox.shrink()
              : Opacity(
                  opacity: gone,
                  child: Text(_live.name, style: SpendWiseType.lead),
                );
        },
      ),
    ),
    body: ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) => _body(context, _live),
    ),
  );

  Widget _body(BuildContext context, AccountViewData account) {
    final entries =
        viewModel.transactions
            .where(
              (item) =>
                  item.accountId == account.id ||
                  item.toAccountId == account.id,
            )
            .toList()
          ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    final now = DateTime.now();
    var month = false;
    var came = 0, went = 0;
    for (final item in entries) {
      final at = item.occurredAt.toLocal();
      if (at.year != now.year || at.month != now.month) continue;
      month = true;
      final moved = _effect(item, account);
      moved > 0 ? came += moved : went -= moved;
    }

    final sides = [
      ('In', came, came > 0 ? SpendWiseColors.keep : SpendWiseColors.fg),
      ('Out', went, SpendWiseColors.fg),
    ];
    // Beside other currencies a nought in one of them is only noise.
    if (account.currency != viewModel.homeCurrency && came + went > 0) {
      sides.removeWhere((it) => it.$2 == 0);
    }
    final waiting = viewModel.waitingEntries(accountId: account.id);
    final shown = _all ? entries : entries.take(_few).toList();
    final tones = viewModel.tonesFor(entries.map((item) => item.category));
    final marks = EntryMarks(viewModel);
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);

    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverPadding(
          padding: side.copyWith(top: 14),
          sliver: SliverList.list(
            children: [
              _card(context, account),
              Reveal(
                child: waiting.isEmpty
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: WaitingLine(
                          waiting: waiting,
                          onTap: () => openWaiting(
                            context,
                            viewModel,
                            waiting,
                            accountId: account.id,
                          ),
                        ),
                      ),
              ),
              if (month)
                AnimatedPadding(
                  duration: Motion.of(context, Motion.base),
                  curve: Motion.curve,
                  padding: EdgeInsets.only(top: waiting.isEmpty ? 24 : 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final (i, (word, minor, color))
                          in sides.indexed) ...[
                        if (i > 0) const SizedBox(width: 16),
                        Expanded(
                          child: _total(
                            i == 0
                                ? '$word, ${DateFormat.MMMM().format(now)}'
                                : word,
                            MoneyViewData(minor, currency: account.currency),
                            color,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 32),
              Eyebrow(entries.isEmpty ? 'Nothing recorded here yet' : 'Recent'),
              const SizedBox(height: 4),
            ],
          ),
        ),
        SliverPadding(
          padding: side,
          sliver: SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (context, i) => EntryRow(
              key: ValueKey(shown[i].id),
              viewModel: viewModel,
              entry: shown[i],
              account: account,
              marks: marks,
              tone: tones.of(shown[i].category),
              meta: [
                if (shown[i].kind != TransactionKind.transfer)
                  shown[i].category,
                DateFormat('d MMM').format(shown[i].occurredAt.toLocal()),
              ].join(' · '),
            ),
          ),
        ),
        SliverPadding(
          padding: side.copyWith(
            bottom: 32 + MediaQuery.viewPaddingOf(context).bottom,
          ),
          sliver: SliverList.list(
            children: [
              if (!_all && entries.length > _few)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _all = true),
                    style: TextButton.styleFrom(
                      foregroundColor: SpendWiseColors.dim,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text('All ${entries.length} entries'),
                  ),
                ),
              const SizedBox(height: 28),
              _settings(context, account),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card(BuildContext context, AccountViewData account) {
    final width = MediaQuery.sizeOf(context).width - SpendWiseTheme.gutter * 2;
    return SizedBox(
      height: faceHeight(context, width),
      child: Hero(
        tag: accountCardTag(account.id),
        curve: cardTravel,
        reverseCurve: Curves.easeInOutCubic,
        child: AccountFace(
          viewModel: viewModel,
          account: account,
          strip: math.max(accountPageStrip, faceStrip(context)),
          whole: true,
        ),
      ),
    );
  }

  Widget _total(String label, MoneyViewData money, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Eyebrow(label),
      const SizedBox(height: 2),
      if (money.currency != viewModel.homeCurrency)
        MoneyFigure(
          money,
          cents: false,
          travel: Motion.slow,
          style: SpendWiseType.amount.copyWith(color: color),
        )
      else
        FittedBox(
          fit: BoxFit.scaleDown,
          child: AnimatedMinor(
            money.minorUnits,
            cents: false,
            style: SpendWiseType.amount.copyWith(color: color),
          ),
        ),
    ],
  );

  Widget _settings(BuildContext context, AccountViewData account) => Panel(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
    child: Column(
      children: [
        _setting(
          'Adjust balance',
          onTap: () => adjustBalance(context, viewModel, account),
        ),
        _setting(
          'Edit account',
          detail: lacksDigits(account)
              ? 'No last digits saved, so alerts cannot be matched to it'
              : null,
          warns: true,
          onTap: () => editAccount(context, viewModel, account),
        ),
        _setting(
          'Icon',
          onTap: () => chooseAccountIcon(context, viewModel, account),
          mark: AccountMark(viewModel: viewModel, account: account, size: 30),
        ),
        // Banknotes send no alerts, so cash is not asked who sends its.
        if (!account.isCash || account.sources.isNotEmpty)
          _setting(
            'Notification sources',
            detail: account.sources.isEmpty
                ? 'None attached'
                : account.sources.map((source) => source.label).join(', '),
            onTap: () => chooseSources(context, viewModel, account),
          ),
        _setting(
          'Remove account',
          color: SpendWiseColors.spend,
          onTap: () async {
            final navigator = Navigator.of(context);
            if (await removeAccount(context, viewModel, account) && mounted) {
              navigator.pop();
            }
          },
        ),
      ],
    ),
  );

  Widget _setting(
    String name, {
    String? detail,
    bool warns = false,
    Color? color,
    Widget? mark,
    required VoidCallback onTap,
  }) => Pressable(
    onTap: onTap,
    child: Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(vertical: 8),
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: SpendWiseType.row.copyWith(color: color)),
                if (detail != null)
                  Text(
                    detail,
                    style: SpendWiseType.meta.copyWith(
                      color: warns ? SpendWiseColors.warning : null,
                    ),
                  ),
              ],
            ),
          ),
          ?mark,
        ],
      ),
    ),
  );
}
