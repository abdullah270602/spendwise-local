import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/currencies.dart';
import '../../app/failure_text.dart';
import '../../app/theme.dart';
import '../../core/money.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/money_figure.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_parts.dart';
import '../transactions/entry_sheets.dart';
import 'debt_matching.dart';
import 'loan_share.dart';
import 'loan_story.dart';

export 'loan_share.dart' show toneForDebtKind;

/// The stories an entry could be the start of. Money that left cannot have been
/// borrowed and money that arrived cannot have been lent, so it is always two.
List<DebtKind> storiesFor(TransactionKind kind) => switch (kind) {
  TransactionKind.expense => const [DebtKind.lent, DebtKind.holding],
  TransactionKind.income => const [DebtKind.borrowed, DebtKind.holding],
  TransactionKind.transfer => const [],
};

/// Marking a movement as somebody else's business.
///
/// A bank alert cannot tell lending from spending. Two facts are needed, whose
/// money and who, and each is asked on its own; [kind] is passed by a caller
/// that has already asked the first.
Future<bool> markAsLoan(
  BuildContext context, {
  required SpendWiseViewModel viewModel,
  required TransactionViewData transaction,
  DebtKind? kind,
}) async {
  final story =
      kind ??
      await showEntrySheet<DebtKind>(
        context,
        (sheet) => EntrySheet(
          title: 'Whose money was it?',
          children: [
            for (final option in storiesFor(transaction.kind))
              ChoiceRow(
                title: option.title,
                selected: false,
                onTap: () => Navigator.pop(sheet, option),
              ),
          ],
        ),
      );
  if (story == null || !context.mounted) return false;
  final marked = await showEntrySheet<bool>(
    context,
    (_) => _MarkLoanSheet(
      viewModel: viewModel,
      transaction: transaction,
      kind: story,
    ),
  );
  return marked ?? false;
}

class _MarkLoanSheet extends StatefulWidget {
  const _MarkLoanSheet({
    required this.viewModel,
    required this.transaction,
    required this.kind,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData transaction;
  final DebtKind kind;

  @override
  State<_MarkLoanSheet> createState() => _MarkLoanSheetState();
}

class _MarkLoanSheetState extends State<_MarkLoanSheet> {
  final who = TextEditingController();
  final note = TextEditingController();
  bool saving = false;
  String? wrong;

  /// Somebody already being tracked, whose total this joins. Null is somebody
  /// new.
  DebtViewData? joins;

  DebtKind get kind => widget.kind;

  List<DebtViewData> get _people =>
      kind.isTheirs && widget.viewModel is DebtTotalSource
      ? peopleOpenTo(
          transaction: widget.transaction,
          debts: widget.viewModel.uiDebts,
        )
      : const [];

  /// What it would come to with this in it.
  MoneyViewData _after(DebtViewData debt) {
    final figure = settlementOf(widget.transaction, debt)!;
    final minor = figure.minorUnits.abs();
    return MoneyViewData(
      debt.net +
          (widget.transaction.kind == TransactionKind.expense ? minor : -minor),
      currency: figure.currency,
    );
  }

  @override
  void initState() {
    super.initState();
    // The counterparty the parser already found is nearly always the person.
    final guess = widget.transaction.title.trim();
    if (guess.isNotEmpty && !guess.toLowerCase().contains('payment')) {
      who.text = guess;
    }
  }

  @override
  void dispose() {
    who.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final people = _people;
    final joins = this.joins;
    return EntrySheet(
      title: kind.sheetTitle,
      detail: switch (kind) {
        DebtKind.lent =>
          'It stops counting as spending, because it is coming back.',
        DebtKind.borrowed =>
          'It stops counting as income, because it goes back later.',
        DebtKind.holding =>
          'It is not yours, so it stays out of what you can spend.',
      },
      children: [
        _Answer(
          viewModel: widget.viewModel,
          amount: widget.transaction.amount,
          tone: toneForDebtKind(kind),
        ),
        const SizedBox(height: 20),
        Eyebrow(kind.partyLabel),
        const SizedBox(height: 8),
        if (people.isNotEmpty) ...[
          for (final debt in people)
            ChoiceRow(
              title: debt.counterparty,
              detail: debt.lent ? 'Owes you' : 'You owe them',
              trailing: widget.viewModel.wordsFor(debt.outstanding),
              tone: toneForDebtKind(debt.kind),
              selected: debt.id == joins?.id,
              onTap: () => setState(() => this.joins = debt),
            ),
          ChoiceRow(
            title: 'Someone else',
            tone: toneForDebtKind(kind),
            selected: joins == null,
            onTap: () => setState(() => this.joins = null),
          ),
          const SizedBox(height: 8),
        ],
        Reveal(
          child: joins == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: SizedBox(
                    width: double.infinity,
                    child: Text(
                      totalWords(
                        widget.viewModel,
                        joins.counterparty,
                        _after(joins),
                      ),
                      style: SpendWiseType.lead,
                    ),
                  ),
                ),
        ),
        Reveal(
          child: joins != null
              ? null
              : Column(
                  children: [
                    TextField(
                      controller: who,
                      autofocus: who.text.isEmpty && people.isEmpty,
                      textCapitalization: TextCapitalization.words,
                      style: SpendWiseType.row,
                      onChanged: (_) {
                        if (wrong != null) setState(() => wrong = null);
                      },
                      decoration: InputDecoration(
                        hintText: 'A name you will recognise later',
                        errorText: wrong,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: note,
                      textCapitalization: TextCapitalization.sentences,
                      style: SpendWiseType.row,
                      decoration: const InputDecoration(
                        hintText: 'Note, if it helps',
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 20),
        PrimaryAction(
          label: joins == null ? kind.openLabel : 'Add it to the total',
          busy: saving,
          onPressed: _save,
        ),
      ],
    );
  }

  Future<void> _save() async {
    final name = who.text.trim();
    final joins = this.joins;
    if (joins == null && name.isEmpty) {
      setState(() => wrong = 'It needs a name to be worth much later.');
      return;
    }
    setState(() => saving = true);
    try {
      if (joins != null) {
        await (widget.viewModel as DebtTotalSource).joinDebt(
          debtId: joins.id,
          entryId: widget.transaction.id,
        );
      } else {
        await widget.viewModel.uiOpenDebt(
          transactionId: widget.transaction.id,
          kind: kind,
          counterparty: name,
          note: note.text,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failureText('Could not record that', error))),
      );
    }
  }
}

/// Takes one entry back out of somebody's total, and says so.
Future<void> takeOut(
  BuildContext context, {
  required SpendWiseViewModel viewModel,
  required TransactionViewData entry,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final source = viewModel as DebtTotalSource;
  final debtId = entry.debtId!;
  try {
    await source.leaveDebt(entry.id);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Counted as ${entry.kind == TransactionKind.income ? 'income' : 'spending'} again',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => source.joinDebt(debtId: debtId, entryId: entry.id),
        ),
      ),
    );
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(content: Text(failureText('Could not take it out', error))),
    );
  }
}

/// The amount a sheet is about, as its largest line.
class _Answer extends StatelessWidget {
  const _Answer({
    required this.viewModel,
    required this.amount,
    required this.tone,
    this.caption,
  });

  final SpendWiseViewModel viewModel;
  final MoneyViewData amount;
  final Color tone;
  final String? caption;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (amount.currency != viewModel.homeCurrency)
        MoneyFigure(
          amount.absolute,
          style: SpendWiseType.figure.copyWith(color: tone),
        )
      else
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: AnimatedMinor(
            amount.minorUnits.abs(),
            style: SpendWiseType.figure.copyWith(color: tone),
          ),
        ),
      if (caption case final line?) ...[
        const SizedBox(height: 4),
        Text(line, style: SpendWiseType.body),
      ],
    ],
  );
}

/// One loan: what is left on it, how much is home, and the two ways it ends.
Future<void> openDebt(
  BuildContext context, {
  required SpendWiseViewModel viewModel,
  required DebtViewData debt,
}) => showEntrySheet<void>(
  context,
  (_) => _DebtSheet(viewModel: viewModel, debt: debt),
);

class _DebtSheet extends StatefulWidget {
  const _DebtSheet({required this.viewModel, required this.debt});

  final SpendWiseViewModel viewModel;
  final DebtViewData debt;

  @override
  State<_DebtSheet> createState() => _DebtSheetState();
}

class _DebtSheetState extends State<_DebtSheet> {
  bool working = false;

  DebtViewData get debt => widget.viewModel.uiDebts.firstWhere(
    (item) => item.id == widget.debt.id,
    orElse: () => widget.debt,
  );

  static String _day(DateTime at) =>
      DateFormat('d MMM yyyy').format(at.toLocal());

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.viewModel,
    builder: (context, _) => _sheet(context, debt),
  );

  Widget _sheet(BuildContext context, DebtViewData current) {
    final left = current.outstanding.minorUnits;
    final note = current.note ?? '';
    return EntrySheet(
      title: current.counterparty,
      action: current.moves.isEmpty
          ? null
          : Transform.translate(
              offset: const Offset(13, 0),
              child: IconButton(
                tooltip: 'Share with them',
                onPressed: () => shareLoan(context, current),
                icon: Icon(
                  Icons.share_outlined,
                  size: 21,
                  color: SpendWiseColors.dim,
                ),
              ),
            ),
      detail: switch (current.kind) {
        DebtKind.lent => 'Owes you, since ${_day(current.openedAt)}',
        DebtKind.borrowed => 'You owe them, since ${_day(current.openedAt)}',
        DebtKind.holding =>
          'You are holding this for them, since ${_day(current.openedAt)}',
      },
      children: [
        _Answer(
          viewModel: widget.viewModel,
          amount: left > 0 ? current.outstanding : current.principal,
          tone: current.isSettled
              ? SpendWiseColors.dim
              : toneForDebtKind(current.kind),
          caption: !current.isSettled
              ? openWord(current.kind)
              : left > 0
              ? 'Written off${_closedOn(current)}, never recorded as coming '
                    'back'
              : 'Settled${_closedOn(current)}',
        ),
        const SizedBox(height: 18),
        LoanShare(viewModel: widget.viewModel, debt: current),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            note,
            style: SpendWiseType.body.copyWith(color: SpendWiseColors.fg),
          ),
        ],
        LoanStory(viewModel: widget.viewModel, debt: current),
        _MatchingEntries(viewModel: widget.viewModel, debt: current),
        const SizedBox(height: 14),
        // A total goes both ways, so it is no one kind.
        if (!current.isTotal)
          Row(
            children: [
              Text('Kind', style: SpendWiseType.eyebrow),
              const SizedBox(width: 16),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Changeable(
                    label: 'Change whose money it was',
                    onTap: working ? null : _refile,
                    alignment: Alignment.centerRight,
                    child: TurningText(
                      current.kind.categoryName,
                      style: SpendWiseType.row,
                      alignment: Alignment.centerRight,
                    ),
                  ),
                ),
              ),
            ],
          ),
        const SizedBox(height: 14),
        if (!current.isSettled) ...[
          PrimaryAction(
            label: switch (current.kind) {
              DebtKind.lent => 'Record cash coming back',
              DebtKind.borrowed => 'Record a repayment in cash',
              DebtKind.holding => 'Record cash handed on',
            },
            busy: working,
            onPressed: _settle,
          ),
          const SizedBox(height: 8),
        ],
        // Writing off can be walked back by recording a repayment. "Not a
        // loan" throws the name, the note and the history away, so it is
        // coloured as the loss it is and asks first.
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.center,
            children: [
              if (!current.isSettled)
                TextButton(
                  onPressed: working ? null : _writeOff,
                  style: TextButton.styleFrom(
                    foregroundColor: SpendWiseColors.fg,
                  ),
                  child: const Text('Write it off'),
                ),
              if (_others(current).isNotEmpty)
                TextButton(
                  onPressed: working ? null : _join,
                  style: TextButton.styleFrom(
                    foregroundColor: SpendWiseColors.fg,
                  ),
                  child: const Text('Join with another'),
                ),
              TextButton(
                onPressed: working ? null : _forget,
                style: TextButton.styleFrom(
                  foregroundColor: SpendWiseColors.spend,
                ),
                child: const Text('Not a loan'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The loans this one could become a single total with.
  List<DebtViewData> _others(DebtViewData current) =>
      current.isSettled ||
          current.isHeld ||
          widget.viewModel is! DebtTotalSource
      ? const []
      : [
          for (final item in widget.viewModel.uiDebts)
            if (item.id != current.id &&
                !item.isSettled &&
                !item.isHeld &&
                item.outstanding.currency == current.outstanding.currency)
              item,
        ];

  Future<void> _join() async {
    final current = debt;
    final from = await showEntrySheet<String>(
      context,
      (_) => _JoinSheet(
        viewModel: widget.viewModel,
        into: current,
        others: _others(current),
      ),
    );
    if (from == null) return;
    await _run(
      () => (widget.viewModel as DebtTotalSource).mergeDebts(
        from: from,
        into: current.id,
      ),
    );
  }

  static String _closedOn(DebtViewData debt) =>
      debt.closedAt == null ? '' : ' on ${_day(debt.closedAt!)}';

  /// Re-filing, not re-entering: anything recorded before a story existed is
  /// sitting under the nearest wrong answer.
  Future<void> _refile() async {
    final current = debt.kind;
    final kind = await showEntrySheet<DebtKind>(
      context,
      (sheet) => EntrySheet(
        title: 'Whose money was it?',
        detail: 'The amount, the date and the name stay as they are.',
        children: [
          for (final option in DebtKind.values)
            ChoiceRow(
              title: option.title,
              tone: toneForDebtKind(option),
              selected: option == current,
              onTap: () => Navigator.pop(sheet, option),
            ),
        ],
      ),
    );
    if (kind == null || kind == current) return;
    await _run(
      () =>
          widget.viewModel.uiChangeDebtKind(debtId: widget.debt.id, kind: kind),
    );
  }

  Future<void> _settle() async {
    final current = debt;
    final amount = await askAmount(
      context,
      title: current.lent
          ? 'How much came back?'
          : 'How much did you hand over?',
      detail:
          'For cash in hand. If it moved through a bank, open that entry and '
          'record it against this loan instead, so it is not counted twice.',
      action: 'Record it',
      current: Money(
        minorUnits: current.outstanding.minorUnits,
        currency: current.principal.currency,
      ),
    );
    if (amount == null) return;
    await _run(
      () => widget.viewModel.uiSettleDebt(
        debtId: current.id,
        amount: MoneyViewData(amount.minorUnits, currency: amount.currency),
      ),
    );
  }

  Future<void> _writeOff() async {
    final sure = await showEntrySheet<bool>(
      context,
      (sheet) => EntrySheet(
        title: 'Write it off?',
        detail:
            'It stops being tracked, without recording any money coming back. '
            'What went out stays out.',
        children: [
          PrimaryAction(
            label: 'Write off ${widget.viewModel.wordsFor(debt.outstanding)}',
            onPressed: () => Navigator.pop(sheet, true),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await _run(() => widget.viewModel.uiCloseDebt(debt.id));
  }

  Future<void> _forget() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('This was never a loan?'),
        content: Text(
          'The record of ${debt.counterparty} and any repayments logged '
          'against it are dropped, and the amount counts as ordinary '
          'spending or income again, whichever way it moved. This cannot '
          'be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SpendWiseColors.spend,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Not a loan'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(() => widget.viewModel.uiRemoveDebt(debt.id), closeAfter: true);
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool closeAfter = false,
  }) async {
    if (!mounted) return;
    setState(() => working = true);
    try {
      await action();
      if (closeAfter && mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(failureText('Could not update this loan', error)),
        ),
      );
    } finally {
      if (mounted) setState(() => working = false);
    }
  }
}

/// Which other loan is the same person's, and what the two come to.
class _JoinSheet extends StatefulWidget {
  const _JoinSheet({
    required this.viewModel,
    required this.into,
    required this.others,
  });

  final SpendWiseViewModel viewModel;
  final DebtViewData into;
  final List<DebtViewData> others;

  @override
  State<_JoinSheet> createState() => _JoinSheetState();
}

class _JoinSheetState extends State<_JoinSheet> {
  DebtViewData? chosen;

  @override
  Widget build(BuildContext context) {
    final chosen = this.chosen;
    return EntrySheet(
      title: 'One total for ${widget.into.counterparty}',
      detail:
          'Everything in both goes into it, and stays out of your spending '
          'and income. They cannot be parted again.',
      children: [
        for (final item in widget.others)
          ChoiceRow(
            title: item.counterparty,
            detail:
                '${item.lent ? 'Owes you' : 'You owe them'}, since '
                '${DateFormat('d MMM').format(item.openedAt)}',
            trailing: widget.viewModel.wordsFor(item.outstanding),
            tone: toneForDebtKind(item.kind),
            selected: item.id == chosen?.id,
            onTap: () => setState(() => this.chosen = item),
          ),
        Reveal(
          child: chosen == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: Text(
                      totalWords(
                        widget.viewModel,
                        widget.into.counterparty,
                        MoneyViewData(
                          widget.into.net + chosen.net,
                          currency: chosen.outstanding.currency,
                        ),
                      ),
                      style: SpendWiseType.lead,
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 18),
        PrimaryAction(
          label: 'Join them',
          onPressed: chosen == null
              ? null
              : () => Navigator.pop(context, chosen.id),
        ),
      ],
    );
  }
}

/// Attaching an entry the bank already reported to a loan that is still open.
///
/// Recording an amount on the loan alone is right for cash, but when the
/// repayment arrived as an alert there are two records of the same money: the
/// loan says it came back, and the ledger still counts it as income. Stamping
/// the entry with the loan is what makes it stop counting.
Future<bool> settleFromEntry(
  BuildContext context, {
  required SpendWiseViewModel viewModel,
  required TransactionViewData transaction,
  DebtViewData? debt,
}) async =>
    await showEntrySheet<bool>(
      context,
      (_) => _SettleFromEntrySheet(
        viewModel: viewModel,
        transaction: transaction,
        preselected: debt,
      ),
    ) ??
    false;

class _SettleFromEntrySheet extends StatefulWidget {
  const _SettleFromEntrySheet({
    required this.viewModel,
    required this.transaction,
    this.preselected,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData transaction;
  final DebtViewData? preselected;

  @override
  State<_SettleFromEntrySheet> createState() => _SettleFromEntrySheetState();
}

class _SettleFromEntrySheetState extends State<_SettleFromEntrySheet> {
  late String? chosen = widget.preselected?.id;
  bool saving = false;

  /// Why the matcher put a loan forward, so a suggested one can say so rather
  /// than appearing at the top by magic.
  Map<String, String> get _reasons => {
    for (final match in debtMatchesFor(
      transaction: widget.transaction,
      debts: widget.viewModel.uiDebts,
      limit: 99,
    ))
      match.debt.id: match.reason,
  };

  @override
  Widget build(BuildContext context) {
    final incoming = widget.transaction.kind == TransactionKind.income;
    final reasons = _reasons;
    final loans =
        debtsOpenTo(
          transaction: widget.transaction,
          debts: widget.viewModel.uiDebts,
        )..sort((a, b) {
          final suggested =
              (reasons.containsKey(b.id) ? 1 : 0) -
              (reasons.containsKey(a.id) ? 1 : 0);
          if (suggested != 0) return suggested;
          return b.openedAt.compareTo(a.openedAt);
        });
    final selected = loans.where((item) => item.id == chosen).firstOrNull;
    final byHand = selected != null && selected.outstanding.minorUnits <= 0;
    // Not asked of a loan settled by hand: nothing is out on one of those by
    // definition, so any entry at all would read as too much.
    final amount = selected == null
        ? null
        : settlementOf(widget.transaction, selected);
    final over = selected == null || amount == null || byHand
        ? 0
        : amount.minorUnits - selected.outstanding.minorUnits;

    return EntrySheet(
      title: incoming ? 'Money coming back' : 'Money going back',
      detail: loans.isEmpty
          ? incoming
                ? 'No open loan is waiting on money coming in.'
                : 'Nothing open is waiting on money going out.'
          : 'It stops counting as ${incoming ? 'income' : 'spending'} and '
                'comes off the loan.',
      children: [
        _Answer(
          viewModel: widget.viewModel,
          amount: widget.transaction.amount,
          tone: selected == null
              ? SpendWiseColors.fg
              : toneForDebtKind(selected.kind),
        ),
        const SizedBox(height: 14),
        for (final loan in loans)
          ChoiceRow(
            title: loan.counterparty,
            detail: reasons[loan.id] == null
                ? '${loan.kind.categoryName} on '
                      '${DateFormat('d MMM').format(loan.openedAt)}'
                : 'Suggested: ${reasons[loan.id]}',
            trailing: widget.viewModel.wordsFor(loan.outstanding),
            tone: toneForDebtKind(loan.kind),
            selected: loan.id == chosen,
            onTap: () => setState(() => chosen = loan.id),
          ),
        // The entry goes onto the loan whole or not at all: recording less
        // would still take all of it out of the month, silently.
        Reveal(
          child: byHand || over > 0
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    byHand
                        ? 'This replaces the '
                              '${widget.viewModel.wordsFor(selected.settledByHand)} you '
                              'recorded on this loan by hand.'
                        : selected!.isTotal
                        ? totalWords(
                            widget.viewModel,
                            selected.counterparty,
                            MoneyViewData(
                              selected.lent ? -over : over,
                              currency: amount!.currency,
                            ),
                          )
                        : 'That is ${widget.viewModel.wordsFor(MoneyViewData(over, currency: amount!.currency))} more than is still '
                              'out. All of it stops counting as '
                              '${incoming ? 'income' : 'spending'}, and the '
                              'loan closes.',
                    style: SpendWiseType.body.copyWith(
                      color: byHand || selected.isTotal
                          ? null
                          : SpendWiseColors.warning,
                    ),
                  ),
                )
              : null,
        ),
        const SizedBox(height: 16),
        PrimaryAction(
          label: 'Record it',
          busy: saving,
          onPressed: selected == null ? null : () => _record(selected),
        ),
      ],
    );
  }

  Future<void> _record(DebtViewData loan) async {
    var amount = settlementOf(widget.transaction, loan);
    if (amount == null) {
      // Lent in one currency and repaid in another. Nobody here can work out
      // what that settles, so it is asked.
      final said = await askAmount(
        context,
        title:
            'How much of the ${formatMoney(loan.outstanding)} does '
            '${formatMoney(widget.transaction.amount.absolute)} settle?',
        action: 'Record it',
        current: Money(
          minorUnits: loan.outstanding.minorUnits,
          currency: loan.outstanding.currency,
        ),
      );
      if (said == null || !mounted) return;
      amount = MoneyViewData(said.minorUnits, currency: said.currency);
    }
    setState(() => saving = true);
    try {
      await widget.viewModel.uiSettleDebt(
        debtId: loan.id,
        amount: amount,
        transactionId: widget.transaction.id,
        // Nothing left out means the loan was settled by hand. Without this
        // the loan would count the same money twice: once as the amount
        // somebody typed, and once as the entry that actually carried it.
        replacingByHand: loan.outstanding.minorUnits <= 0,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failureText('Could not record that', error))),
      );
    }
  }
}

/// Entries the ledger already holds that look like this loan coming home.
///
/// Above the cash action on purpose: typing the figure by hand settles the
/// loan and leaves the same money still counted as income, so the right
/// answer is put nearer.
class _MatchingEntries extends StatelessWidget {
  const _MatchingEntries({required this.viewModel, required this.debt});

  final SpendWiseViewModel viewModel;
  final DebtViewData debt;

  @override
  Widget build(BuildContext context) {
    final entries = entriesMatching(
      debt: debt,
      transactions: viewModel.transactions,
    );
    if (entries.isEmpty) return const SizedBox.shrink();
    final counted = debt.lent ? 'income' : 'spending';
    // Nothing left out means the figure was typed in, so the entry that
    // brought the money is still in the month. This is the only way back.
    final byHand = debt.outstanding.minorUnits <= 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 22),
        Text(
          byHand
              ? 'Was this the money?'
              : entries.length == 1
              ? 'This entry could be it'
              : 'These entries could be it',
          style: SpendWiseType.lead,
        ),
        const SizedBox(height: 4),
        Text(
          byHand
              ? 'You recorded this loan as an amount, so the entry that '
                    'brought the money is still counted as $counted. '
                    'Recording it replaces what you typed.'
              : 'Recording it here stops it counting as $counted.',
          style: SpendWiseType.body,
        ),
        const SizedBox(height: 6),
        for (final entry in entries)
          Semantics(
            button: true,
            child: Pressable(
              onTap: () => settleFromEntry(
                context,
                viewModel: viewModel,
                transaction: entry,
                debt: debt,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Disc(color: toneForDebtKind(debt.kind), size: 26),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(entry.title, style: SpendWiseType.row),
                          const SizedBox(height: 2),
                          Text(
                            DateFormat('d MMM').format(entry.occurredAt),
                            style: SpendWiseType.meta,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      viewModel.wordsFor(entry.amount),
                      style: SpendWiseType.rowStrong,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
