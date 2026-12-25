import 'package:flutter/material.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/currency.dart';
import '../../core/money.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../accounts/account_mark.dart';
import '../shell/spendwise_view_model.dart';
import 'manual_transaction_sheet.dart' show GroupedAmountFormatter;

/// Raises a sheet that asks one question.
Future<T?> showEntrySheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      sheetAnimationStyle: AnimationStyle(
        duration: Motion.of(context, Motion.slow),
        reverseDuration: Motion.of(context, Motion.base),
        curve: Motion.curve,
      ),
      builder: builder,
    );

/// The frame every one of those sheets shares: the question, a line about it
/// when it needs one, and the ways to answer.
class EntrySheet extends StatelessWidget {
  const EntrySheet({
    super.key,
    required this.title,
    required this.children,
    this.detail,
  });

  final String title;
  final String? detail;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      SpendWiseTheme.gutter,
      0,
      SpendWiseTheme.gutter,
      MediaQuery.viewInsetsOf(context).bottom +
          MediaQuery.viewPaddingOf(context).bottom +
          20,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: SpendWiseType.title),
        if (detail case final line?) ...[
          const SizedBox(height: 6),
          Text(line, style: SpendWiseType.body),
        ],
        const SizedBox(height: 18),
        ...children,
      ],
    ),
  );
}

/// One answer among several. The disc fills out when it is the one chosen.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.detail,
    this.trailing,
    this.tone,
    this.mark,
  });

  /// Stands in for the disc where the answer has a face of its own.
  final Widget? mark;

  final String title;
  final String? detail;
  final String? trailing;
  final bool selected;
  final Color? tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    inMutuallyExclusiveGroup: true,
    child: Opacity(
      opacity: onTap == null ? .45 : 1,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                mark ??
                    Disc(
                      size: 26,
                      color: selected
                          ? tone ?? SpendWiseColors.keep
                          : SpendWiseColors.dim,
                      share: selected ? 1 : .03,
                    ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: selected
                            ? SpendWiseType.rowStrong
                            : SpendWiseType.row,
                      ),
                      if (detail case final line?) ...[
                        const SizedBox(height: 2),
                        Text(line, style: SpendWiseType.meta),
                      ],
                    ],
                  ),
                ),
                if (trailing case final figure?) ...[
                  const SizedBox(width: 12),
                  Flexible(
                    flex: 0,
                    child: Text(
                      figure,
                      style: SpendWiseType.rowStrong.copyWith(
                        color: selected ? null : SpendWiseColors.dim,
                      ),
                    ),
                  ),
                ],
                if (mark != null && selected) ...[
                  const SizedBox(width: 10),
                  Icon(
                    Icons.check_rounded,
                    size: 20,
                    color: SpendWiseColors.keep,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// What kind of movement this was.
Future<TransactionKind?> askKind(
  BuildContext context, {
  required TransactionKind current,
  required bool canTransfer,
}) => showEntrySheet(
  context,
  (sheet) => EntrySheet(
    title: 'What was this?',
    children: [
      for (final (kind, title, detail, tone) in [
        (
          TransactionKind.expense,
          'Expense',
          'It left you',
          SpendWiseColors.spend,
        ),
        (
          TransactionKind.income,
          'Income',
          'It came to you',
          SpendWiseColors.keep,
        ),
        (
          TransactionKind.transfer,
          'Transfer',
          canTransfer
              ? 'It moved between your own accounts'
              : 'Needs a second account of yours to move to',
          SpendWiseColors.mine,
        ),
      ])
        ChoiceRow(
          title: title,
          detail: detail,
          tone: tone,
          selected: kind == current,
          onTap: kind == TransactionKind.transfer && !canTransfer
              ? null
              : () => Navigator.pop(sheet, kind),
        ),
    ],
  ),
);

/// Which account. Returns its id.
Future<String?> askAccount(
  BuildContext context, {
  required String title,
  required SpendWiseViewModel viewModel,
  required Iterable<AccountViewData> accounts,
  String? current,
}) => showEntrySheet(
  context,
  (sheet) => EntrySheet(
    title: title,
    detail: accounts.isEmpty ? 'Add an account in Accounts first.' : null,
    children: [
      for (final account in accounts)
        ChoiceRow(
          title: account.name,
          mark: AccountMark(viewModel: viewModel, account: account, size: 32),
          trailing: formatAmount(account.balance, cents: false),
          selected: account.id == current,
          onTap: () => Navigator.pop(sheet, account.id),
        ),
    ],
  ),
);

/// Who it was with, as the owner would write it.
Future<String?> askName(
  BuildContext context, {
  required String title,
  required String current,
  String? detail,
}) => showEntrySheet(
  context,
  (_) => _NameSheet(title: title, current: current, detail: detail),
);

class _NameSheet extends StatefulWidget {
  const _NameSheet({
    required this.title,
    required this.current,
    required this.detail,
  });

  final String title, current;
  final String? detail;

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final _name = TextEditingController(text: widget.current)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.current.length,
    );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => EntrySheet(
    title: widget.title,
    detail: widget.detail,
    children: [
      TextField(
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        style: SpendWiseType.lead,
        onSubmitted: (_) => _done(),
      ),
      const SizedBox(height: 18),
      ListenableBuilder(
        listenable: _name,
        builder: (context, _) => PrimaryAction(
          label: 'Rename',
          onPressed: _name.text.trim().isEmpty ? null : _done,
        ),
      ),
    ],
  );
}

/// How much. [homeCurrency] is offered only where it is genuinely in question:
/// a card in one currency charged in another, where the alert never states
/// what the charge cost and only the owner can.
Future<Money?> askAmount(
  BuildContext context, {
  required String title,
  required String action,
  required Money current,
  String? detail,
  String? homeCurrency,
  bool startAtHome = false,
}) => showEntrySheet(
  context,
  (_) => _AmountSheet(
    title: title,
    action: action,
    current: current,
    detail: detail,
    homeCurrency: homeCurrency == current.currency ? null : homeCurrency,
    startAtHome: startAtHome,
  ),
);

class _AmountSheet extends StatefulWidget {
  const _AmountSheet({
    required this.title,
    required this.action,
    required this.current,
    required this.detail,
    required this.homeCurrency,
    required this.startAtHome,
  });

  final String title, action;
  final Money current;
  final String? detail, homeCurrency;
  final bool startAtHome;

  @override
  State<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<_AmountSheet> {
  late String _currency = widget.startAtHome && widget.homeCurrency != null
      ? widget.homeCurrency!
      : widget.current.currency;
  late final _amount = TextEditingController(text: _suggested);
  String? _wrong;

  /// The figure on file, and nothing at all in the other currency: forty-two
  /// dollars offered as forty-two rupees is a wrong answer one tap from being
  /// kept.
  String get _suggested =>
      _currency == widget.current.currency ? _written(widget.current) : '';

  static String _written(Money money) {
    final digits = minorDigitsFor(money.currency);
    final all = money.minorUnits.abs().toString().padLeft(digits + 1, '0');
    final whole = all.substring(0, all.length - digits);
    final rest = all.substring(all.length - digits);
    return GroupedAmountFormatter.group(
      int.parse('0$rest') == 0 ? whole : '$whole.$rest',
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _done() {
    final typed = Money.tryParseTyped(_amount.text, currency: _currency);
    if (typed == null || typed.isZero || typed.isNegative) {
      setState(() => _wrong = 'Enter an amount above zero.');
      return;
    }
    Navigator.pop(context, typed);
  }

  @override
  Widget build(BuildContext context) {
    final home = widget.homeCurrency;
    return EntrySheet(
      title: widget.title,
      detail: home == null
          ? widget.detail
          : 'Charged in ${widget.current.currency}, and the account keeps '
                '$home. Give it in $home and the balance moves by what it '
                'really cost.',
      children: [
        if (home != null) ...[
          ViewToggle(
            options: [widget.current.currency, home],
            selected: _currency == home ? 1 : 0,
            onSelected: (index) => setState(() {
              _currency = index == 1 ? home : widget.current.currency;
              _amount.text = _suggested;
              _wrong = null;
            }),
          ),
          const SizedBox(height: 14),
        ],
        TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [GroupedAmountFormatter()],
          style: SpendWiseType.figure.copyWith(fontSize: 30),
          onChanged: (_) {
            if (_wrong != null) setState(() => _wrong = null);
          },
          onSubmitted: (_) => _done(),
          decoration: InputDecoration(
            prefixText: '$_currency ',
            prefixStyle: SpendWiseType.lead.copyWith(
              color: SpendWiseColors.dim,
            ),
            errorText: _wrong,
          ),
        ),
        const SizedBox(height: 18),
        PrimaryAction(label: widget.action, onPressed: _done),
      ],
    );
  }
}
