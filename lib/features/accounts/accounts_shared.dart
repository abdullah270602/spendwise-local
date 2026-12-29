import 'package:flutter/material.dart';

import '../../app/currencies.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/currency_kit.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../debts/debt_sheets.dart' as debt_sheets;
import '../shell/spendwise_view_model.dart';
import 'account_sheets.dart';
import 'wallet/leather.dart';

/// What Accounts says, worked out once, however it is drawn.
class AccountsFigures {
  /// Every account, with [available], [saved] and [held] in the home currency.
  /// Given a [currency], only the accounts kept in it, and their own totals.
  AccountsFigures(SpendWiseViewModel viewModel, {String? currency})
    : balance = viewModel.balanceIn(currency ?? viewModel.homeCurrency),
      accounts = [
        for (final item in _ordered(viewModel))
          if (currency == null || item.currency == currency) item,
      ],
      removed = viewModel.uiLastDeletedAccount;

  final CurrencyBalance balance;

  /// The leading currency's first, and the largest first within each: fifty
  /// thousand rupees is not more than two thousand dollars.
  final List<AccountViewData> accounts;
  final DeletedAccountViewData? removed;

  static List<AccountViewData> _ordered(SpendWiseViewModel viewModel) {
    final order = viewModel.currencies;
    return [...viewModel.accounts]..sort((a, b) {
      final by = order.indexOf(a.currency).compareTo(order.indexOf(b.currency));
      return by != 0
          ? by
          : b.balance.minorUnits.compareTo(a.balance.minorUnits);
    });
  }

  late final everyday = accounts.where((item) => item.isIncluded).toList();
  late final savings = accounts.where((item) => !item.isIncluded).toList();
  int get available => balance.available;
  int get saved => balance.saved;

  /// Held for somebody else in the everyday accounts.
  int get held => balance.held;

  /// Cash does not count towards having set anything up: it arrives on its
  /// own the moment setup finishes, and counting it would mean nobody is ever
  /// told to add the bank the whole app reads from.
  bool get isEmpty =>
      accounts.isEmpty ||
      (removed == null && accounts.every((account) => account.isCash));
}

/// The screen's name and the way to add to it.
class AccountsHeader extends StatelessWidget {
  const AccountsHeader({
    super.key,
    required this.viewModel,
    this.action,
    this.currency,
  });

  final SpendWiseViewModel viewModel;

  /// What can be done with the accounts as they are drawn.
  final Widget? action;

  /// The one being looked at, which is what another account is likely in.
  final String? currency;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      SpendWiseTheme.gutter,
      10,
      SpendWiseTheme.gutter - 12,
      0,
    ),
    child: Row(
      children: [
        const Expanded(child: Text('Accounts', style: SpendWiseType.title)),
        ?action,
        IconButton(
          onPressed: () => addAccount(context, viewModel, currency: currency),
          tooltip: 'Add account',
          icon: Icon(Icons.add_rounded, size: 23, color: SpendWiseColors.dim),
        ),
      ],
    ),
  );
}

/// Accounts before there are any.
class NoAccounts extends StatelessWidget {
  const NoAccounts({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(
          SpendWiseTheme.gutter,
          10,
          SpendWiseTheme.gutter,
          26,
        ),
        // As tall as it is once there is something to do beside it.
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          child: const Align(
            alignment: Alignment.centerLeft,
            heightFactor: 1,
            child: Text('Accounts', style: SpendWiseType.title),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter),
        child: EmptyWallet(),
      ),
      RestState(
        headline: 'No accounts yet.',
        detail:
            'Add the bank or wallet your alerts come from. Its card goes in '
            'here.',
        action: FilledButton(
          onPressed: () => addAccount(context, viewModel),
          child: const Text('Add your first account'),
        ),
      ),
    ],
  );
}

/// The everyday wallet, unstrapped and held open wide enough to see that there
/// is nothing in it.
class EmptyWallet extends StatelessWidget {
  /// Not const: it would keep the leather it had when another is chosen.
  // ignore: prefer_const_constructors_in_immutables
  EmptyWallet({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final cut = WalletCut(space.maxWidth);
      final ratio = MediaQuery.devicePixelRatioOf(context);
      // An open wallet with cards in it shows one rim of its lining.
      final mouth = cut.rim * 2;
      return ExcludeSemantics(
        child: SizedBox(
          height: mouth + cut.front.height + 14,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                height: cut.front.height * .5,
                child: CustomPaint(painter: WalletBack(ratio, savings: false)),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: mouth,
                height: cut.front.height,
                child: CustomPaint(
                  painter: WalletFront(
                    ratio,
                    savings: false,
                    words: 'EVERYDAY',
                    type: 10,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// What follows the accounts however they are drawn: the one warning, and the
/// money that sits with other people.
class AccountsNotes extends StatelessWidget {
  const AccountsNotes({super.key, required this.viewModel, this.only});

  final SpendWiseViewModel viewModel;

  /// The one currency being looked at, or null for all of them.
  final String? only;

  @override
  Widget build(BuildContext context) {
    final undigited = viewModel.accounts.where(lacksDigits).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (undigited.isNotEmpty) _warning(context, undigited),
        Turning(
          turn: only ?? '',
          child: OpenLoans(viewModel: viewModel, only: only),
        ),
      ],
    );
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
}

/// Outlives the undo in the snackbar, for whoever notices tomorrow.
class RemovedAccount extends StatelessWidget {
  const RemovedAccount({
    super.key,
    required this.viewModel,
    required this.account,
  });

  final SpendWiseViewModel viewModel;
  final DeletedAccountViewData account;

  @override
  Widget build(BuildContext context) => Padding(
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
          onPressed: () =>
              restoreAccount(ScaffoldMessenger.of(context), viewModel, account),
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

/// Lent money is still yours; borrowed money is not; held money never was.
/// None of the three sits in an account of its own, so the screen says so or
/// the total lies. One line each, opening onto the people behind it.
class OpenLoans extends StatefulWidget {
  const OpenLoans({super.key, required this.viewModel, this.only});

  final SpendWiseViewModel viewModel;
  final String? only;

  @override
  State<OpenLoans> createState() => _LoansState();
}

class _LoansState extends State<OpenLoans> {
  DebtKind? _open;

  @override
  Widget build(BuildContext context) {
    final debts = widget.viewModel.uiDebts.where(
      (item) =>
          !item.isSettled &&
          (widget.only == null || item.outstanding.currency == widget.only),
    );
    final kinds = [
      for (final (kind, name) in const [
        (DebtKind.lent, 'Owed to you'),
        (DebtKind.borrowed, 'You owe'),
        (DebtKind.holding, 'Holding for someone'),
      ])
        // Two currencies are two sums, so two lines.
        for (final currency in {
          widget.viewModel.homeCurrency,
          for (final item in debts) item.outstanding.currency,
        })
          if (debts
                  .where(
                    (item) =>
                        item.kind == kind &&
                        item.outstanding.currency == currency,
                  )
                  .toList()
              case final items when items.isNotEmpty)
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
          owing: MoneyViewData(
            items.fold(0, (sum, item) => sum + item.outstanding.minorUnits),
            currency: items.first.outstanding.currency,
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
                          owing: item.outstanding,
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

  String? _progress(DebtViewData debt) => debt.isPartlyPaid
      ? '${formatAmount(debt.settled, cents: false)} of '
            '${widget.viewModel.wordsFor(debt.principal, cents: false)} back'
      : null;

  Widget _line({
    required String name,
    required String? detail,
    required MoneyViewData owing,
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
            RowFigure(widget.viewModel.wordsFor(owing, cents: false)),
          ],
        ),
      ),
    ),
  );
}
