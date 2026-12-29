import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/category_tones.dart';
import '../../app/currencies.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/currency.dart';
import '../../core/money.dart';
import '../../widgets/entry_mark.dart';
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

/// What a change leaves behind: what happened, and the way back.
SnackBar changeReceipt(String said, {required VoidCallback onUndo}) => SnackBar(
  content: Text(said),
  duration: const Duration(seconds: 6),
  // Flutter keeps a bar with an action until somebody answers it. Nothing is
  // being asked here: the change is already kept, and this leaves by itself.
  persist: false,
  action: SnackBarAction(label: 'Undo', onPressed: onUndo),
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
          trailing: viewModel.wordsFor(account.balance, cents: false),
          selected: account.id == current,
          onTap: () => Navigator.pop(sheet, account.id),
        ),
    ],
  ),
);

/// Which of [entries]. Touching one answers.
Future<TransactionViewData?> askEntry(
  BuildContext context, {
  required String title,
  required String detail,
  required SpendWiseViewModel viewModel,
  required Iterable<TransactionViewData> entries,
}) {
  final marks = EntryMarks(viewModel);
  return showEntrySheet(
    context,
    (sheet) => EntrySheet(
      title: title,
      detail: detail,
      children: [
        for (final item in entries)
          RegisterRow(
            name: item.title,
            meta:
                '${DateFormat('d MMM').format(item.occurredAt.toLocal())} · '
                '${item.accountName}',
            amount: viewModel.wordsFor(item.amount.absolute),
            amountColor: item.kind == TransactionKind.income
                ? SpendWiseColors.keep
                : SpendWiseColors.spend,
            mark: marks.of(
              item,
              viewModel.tonesFor([item.category]).of(item.category),
            ),
            onTap: () => Navigator.pop(sheet, item),
          ),
      ],
    ),
  );
}

/// When it was: a day and then a time, with the pickers an entry is first
/// typed with. Null if either was left, or if nothing changed.
Future<DateTime?> askWhen(BuildContext context, DateTime current) async {
  final last = DateTime.now().add(const Duration(days: 1));
  final date = await showDatePicker(
    context: context,
    initialDate: current,
    firstDate: current.year < 2000 ? current : DateTime(2000),
    lastDate: current.isAfter(last) ? current : last,
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(current),
  );
  if (time == null) return null;
  final kept = DateUtils.isSameDay(date, current);
  return kept && time == TimeOfDay.fromDateTime(current)
      ? null
      : DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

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

/// How much. In the currency [current] is in, and no other: what a charge in
/// another currency came to is asked by the cost sheet.
Future<Money?> askAmount(
  BuildContext context, {
  required String title,
  required String action,
  required Money current,
  String? detail,
}) => showEntrySheet(
  context,
  (_) => _AmountSheet(
    title: title,
    action: action,
    current: current,
    detail: detail,
  ),
);

/// [money] as somebody would have typed it.
String typedAmount(Money money) {
  final digits = minorDigitsFor(money.currency);
  final all = money.minorUnits.abs().toString().padLeft(digits + 1, '0');
  final whole = all.substring(0, all.length - digits);
  final rest = all.substring(all.length - digits);
  return GroupedAmountFormatter.group(
    int.parse('0$rest') == 0 ? whole : '$whole.$rest',
  );
}

/// The one large field a figure is typed into, its currency standing in front.
class AmountEntry extends StatelessWidget {
  const AmountEntry({
    super.key,
    required this.controller,
    required this.currency,
    required this.onSubmitted,
    this.onChanged,
    this.hint,
    this.error,
    this.below = 20,
  });

  final TextEditingController controller;
  final String currency;
  final VoidCallback onSubmitted;
  final ValueChanged<String>? onChanged;
  final String? hint, error;

  /// How much under the field has to stay above the keyboard with it.
  final double below;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: true,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [GroupedAmountFormatter()],
    style: SpendWiseType.figure.copyWith(fontSize: 30),
    scrollPadding: EdgeInsets.fromLTRB(20, 20, 20, below),
    onChanged: onChanged,
    onSubmitted: (_) => onSubmitted(),
    decoration: InputDecoration(
      prefixText: '$currency ',
      prefixStyle: SpendWiseType.lead.copyWith(color: SpendWiseColors.dim),
      hintText: hint,
      hintStyle: SpendWiseType.figure.copyWith(
        fontSize: 30,
        color: SpendWiseColors.edge,
      ),
      errorText: error,
    ),
  );
}

class _AmountSheet extends StatefulWidget {
  const _AmountSheet({
    required this.title,
    required this.action,
    required this.current,
    required this.detail,
  });

  final String title, action;
  final Money current;
  final String? detail;

  @override
  State<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<_AmountSheet> {
  late final _amount = TextEditingController(text: typedAmount(widget.current));
  String? _wrong;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _done() {
    final typed = Money.tryParseTyped(
      _amount.text,
      currency: widget.current.currency,
    );
    if (typed == null || typed.isZero || typed.isNegative) {
      setState(() => _wrong = 'Enter an amount above zero.');
      return;
    }
    Navigator.pop(context, typed);
  }

  @override
  Widget build(BuildContext context) => EntrySheet(
    title: widget.title,
    detail: widget.detail,
    children: [
      AmountEntry(
        controller: _amount,
        currency: widget.current.currency,
        error: _wrong,
        onChanged: (_) {
          if (_wrong != null) setState(() => _wrong = null);
        },
        onSubmitted: _done,
      ),
      const SizedBox(height: 18),
      PrimaryAction(label: widget.action, onPressed: _done),
    ],
  );
}
