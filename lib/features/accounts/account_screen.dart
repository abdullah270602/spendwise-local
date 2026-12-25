import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/category_tones.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/transaction_details_screen.dart';
import 'account_plates.dart';
import 'account_mark.dart';
import 'account_sheets.dart';
import 'accounts_shared.dart';

/// "Wallet ··9012": what an account is and which one.
String accountDetail(AccountViewData account) => [
  accountTypeLabel(account.type),
  if (account.suffix.isNotEmpty) '··${account.suffix}',
].join(' ');

/// What one entry did to one account: the rule the balance itself is made by,
/// so a trace walked back from today ends on the figure above it.
int _effect(TransactionViewData item, String account) {
  final amount = item.amount.minorUnits.abs();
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

  SpendWiseViewModel get viewModel => widget.viewModel;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) => _body(
        context,
        viewModel.accounts
                .where((item) => item.id == widget.account.id)
                .firstOrNull ??
            widget.account,
      ),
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
    final month = [
      for (final item in entries)
        if (item.occurredAt.toLocal() case final at
            when at.year == now.year && at.month == now.month)
          (day: at.day, moved: _effect(item, account.id)),
    ];
    var came = 0, went = 0;
    final daily = List.filled(now.day, 0);
    for (final entry in month) {
      entry.moved > 0 ? came += entry.moved : went -= entry.moved;
      daily[math.min(entry.day, now.day) - 1] += entry.moved;
    }
    final trace = List.filled(now.day + 1, account.balance.minorUnits);
    for (var i = now.day; i > 0; i--) {
      trace[i - 1] = trace[i] - daily[i - 1];
    }

    final shown = _all ? entries : entries.take(_few).toList();
    final tones = viewModel.tonesFor(entries.map((item) => item.category));
    final largest = shown.fold<int>(
      1,
      (best, item) => math.max(best, item.amount.minorUnits.abs()),
    );
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: side.copyWith(top: 4),
          sliver: SliverList.list(
            children: [
              Text(account.name, style: SpendWiseType.title),
              const SizedBox(height: 2),
              Text(
                [
                  accountDetail(account),
                  if (account.institution.isNotEmpty &&
                      account.institution != account.name)
                    account.institution,
                ].join(' · '),
                style: SpendWiseType.eyebrow,
              ),
              const SizedBox(height: 22),
              BalanceFigure(account.balance.minorUnits),
              if (month.length > 1) ...[
                const SizedBox(height: 18),
                Semantics(
                  image: true,
                  label: 'Balance through ${DateFormat.MMMM().format(now)}',
                  child: BalanceLine(
                    points: trace,
                    color: accountTone(account),
                    height: 88,
                  ),
                ),
              ],
              if (month.isNotEmpty) ...[
                const SizedBox(height: 20),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: _total(
                        'In, ${DateFormat.MMMM().format(now)}',
                        came,
                        came > 0 ? SpendWiseColors.keep : SpendWiseColors.fg,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(child: _total('Out', went, SpendWiseColors.fg)),
                  ],
                ),
              ],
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
            itemBuilder: (context, i) =>
                _entry(shown[i], account, tones, largest),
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

  Widget _total(String label, int minor, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Eyebrow(label),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedMinor(
          minor,
          cents: false,
          style: SpendWiseType.amount.copyWith(color: color),
        ),
      ),
    ],
  );

  Widget _entry(
    TransactionViewData item,
    AccountViewData account,
    CategoryTones tones,
    int largest,
  ) {
    final own = item.kind == TransactionKind.transfer;
    return Builder(
      builder: (row) => RegisterRow(
        name: item.title,
        meta: [
          if (!own) item.category,
          DateFormat('d MMM').format(item.occurredAt.toLocal()),
        ].join(' · '),
        // Signed for a transfer too: within one account it has a direction.
        amount: formatMinor(_effect(item, account.id), signed: true),
        amountColor: switch (item.kind) {
          TransactionKind.income => SpendWiseColors.keep,
          TransactionKind.expense => SpendWiseColors.spend,
          TransactionKind.transfer => SpendWiseColors.mine,
        },
        ownTransfer: own,
        pending: !item.isReviewed,
        disc: own ? SpendWiseColors.mine : tones.of(item.category),
        share: item.amount.minorUnits.abs() / largest,
        onTap: () => Navigator.push(
          row,
          growRoute<void>(
            row,
            (_) => TransactionDetailsScreen(
              viewModel: viewModel,
              transaction: item,
            ),
          ),
        ),
      ),
    );
  }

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
