import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/currencies.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/money_figure.dart';
import '../../widgets/shape_kit.dart';
import '../debts/debt_matching.dart';
import '../debts/debt_sheets.dart' as debt_sheets;
import '../debts/loan_share.dart';
import '../shell/spendwise_view_model.dart';
import 'entry_parts.dart';

/// The loan this entry belongs to: what is still out on it, how much is home,
/// and the payments that brought it.
class AttachedLoan extends StatelessWidget {
  const AttachedLoan({
    super.key,
    required this.viewModel,
    required this.entry,
    required this.debt,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData entry;
  final DebtViewData debt;

  /// All of it came home. A loan written off is closed with money still out,
  /// and calling that finished would invent a repayment.
  bool get _finished =>
      debt.isSettled && debt.settled.minorUnits >= debt.principal.minorUnits;

  @override
  Widget build(BuildContext context) {
    final payments = _payments;
    // The opening leg of a loan moves the way the loan does; a payment into
    // it moves the other way. Nothing else tells the two apart.
    final paidInto = (entry.kind == TransactionKind.income) == debt.lent;
    final history = Column(
      children: [
        if (payments.length > 3)
          _Payment(label: '${payments.length - 3} earlier', figure: ''),
        for (final item
            in payments.length > 3
                ? payments.sublist(payments.length - 3)
                : payments)
          item,
      ],
    );
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            // The date goes under a name it has no room beside.
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 12,
              children: [
                Text(debt.counterparty, style: SpendWiseType.row),
                Text(_when, style: SpendWiseType.meta),
              ],
            ),
          ),
          if (!_finished) ...[
            const SizedBox(height: 6),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 7,
              children: [
                Text.rich(
                  figureSpan(
                    viewModel.wordsFor(debt.outstanding),
                    style: SpendWiseType.amount.copyWith(
                      color: toneForDebtKind(debt.kind),
                    ),
                  ),
                ),
                Text(openWord(debt.kind), style: SpendWiseType.body),
              ],
            ),
          ],
          const SizedBox(height: 14),
          LoanShare(viewModel: viewModel, debt: debt),
          if (debt.isTotal) ...[
            const SizedBox(height: 4),
            Text(
              entry.kind == TransactionKind.income
                  ? 'Not counted as income.'
                  : 'Not counted as spending.',
              style: SpendWiseType.meta,
            ),
          ] else if (paidInto) ...[
            const SizedBox(height: 4),
            Text(switch (debt.kind) {
              DebtKind.lent => 'Not counted as income.',
              DebtKind.borrowed => 'Not counted as spending.',
              DebtKind.holding => 'Not spending: it was never yours.',
            }, style: SpendWiseType.meta),
          ],
          if (payments.isNotEmpty) ...[
            const SizedBox(height: 10),
            // A finished loan is history, so the proof of it is folded.
            if (_finished)
              Disclosure(
                title: debt.isTotal
                    ? 'What went both ways'
                    : 'How it came back',
                sub:
                    '${payments.length} '
                    'payment${payments.length == 1 ? '' : 's'}',
                child: history,
              )
            else
              history,
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 20,
            children: [
              TextButton(
                onPressed: () => debt_sheets.openDebt(
                  context,
                  viewModel: viewModel,
                  debt: debt,
                ),
                style: quietAction,
                child: Text(
                  debt.isTotal
                      ? 'Open the total'
                      : switch (debt.kind) {
                          DebtKind.lent => 'Open the loan',
                          DebtKind.borrowed => 'Open the debt',
                          DebtKind.holding => 'Open what you are holding',
                        },
                ),
              ),
              if (debt.isTotal)
                TextButton(
                  onPressed: () => debt_sheets.takeOut(
                    context,
                    viewModel: viewModel,
                    entry: entry,
                  ),
                  style: quietAction.copyWith(
                    foregroundColor: WidgetStatePropertyAll(
                      SpendWiseColors.dim,
                    ),
                  ),
                  child: const Text('Take this entry out'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String get _when {
    String day(DateTime at) => DateFormat('d MMM').format(at.toLocal());
    final closed = debt.closedAt;
    if (closed == null) return 'Since ${day(debt.openedAt)}';
    return '${_finished ? 'Settled' : 'Written off'} ${day(closed)}';
  }

  /// Every payment into the loan this screen can see, oldest first.
  ///
  /// Read off the entries themselves, since no view model surfaces the
  /// settlements. What was typed in as a bare amount has no entry, so it is
  /// carried as a row of its own.
  List<_Payment> get _payments {
    final items =
        viewModel.transactions
            .where(
              (item) =>
                  item.debtId == debt.id &&
                  (debt.isTotal ||
                      (item.kind == TransactionKind.income) == debt.lent),
            )
            .toList()
          ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    return [
      for (final item in items)
        _Payment(
          label: [
            DateFormat('d MMM').format(item.occurredAt.toLocal()),
            if (item.id == entry.id) 'this entry',
          ].join(', '),
          // Which way it went is said only where it can go both.
          figure: viewModel.wordsFor(
            debt.isTotal && item.kind == TransactionKind.expense
                ? MoneyViewData(
                    -item.amount.minorUnits.abs(),
                    currency: item.amount.currency,
                  )
                : item.amount.absolute,
            signed: debt.isTotal,
          ),
          lit: item.id == entry.id,
        ),
      if (debt.settledByHand.minorUnits > 0)
        _Payment(
          label: 'Recorded by hand',
          figure: viewModel.wordsFor(debt.settledByHand),
        ),
      if (debt.handNet.minorUnits != 0)
        _Payment(
          label: 'Without an entry',
          figure: viewModel.wordsFor(
            MoneyViewData(
              -debt.handNet.minorUnits,
              currency: debt.handNet.currency,
            ),
            signed: true,
          ),
        ),
    ];
  }
}

class _Payment extends StatelessWidget {
  const _Payment({required this.label, required this.figure, this.lit = false});

  final String label, figure;
  final bool lit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: SpendWiseType.meta.copyWith(
              color: lit ? SpendWiseColors.fg : null,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text.rich(
          figureSpan(
            figure,
            style: SpendWiseType.rowStrong.copyWith(
              fontSize: 14,
              color: lit ? SpendWiseColors.fg : SpendWiseColors.dim,
            ),
          ),
        ),
      ],
    ),
  );
}

/// A text action that starts where the text above it starts.
final quietAction = TextButton.styleFrom(
  padding: EdgeInsets.zero,
  minimumSize: const Size(kMinInteractiveDimension, kMinInteractiveDimension),
  alignment: Alignment.centerLeft,
);

/// The one loan this entry most looks like, put as a question.
///
/// Never acted on by itself: a loan the owner believes is closed is money
/// they will never ask for again.
class LoanSuggestion extends StatelessWidget {
  const LoanSuggestion({
    super.key,
    required this.viewModel,
    required this.entry,
    required this.matches,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData entry;
  final List<DebtMatch> matches;

  @override
  Widget build(BuildContext context) {
    final match = matches.first;
    final debt = match.debt;
    final others = matches.length - 1;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(switch (debt.kind) {
            DebtKind.lent => 'Is this ${debt.counterparty} paying you back?',
            DebtKind.borrowed =>
              'Is this you paying ${debt.counterparty} back?',
            DebtKind.holding => 'Is this ${debt.counterparty} money going on?',
          }, style: SpendWiseType.lead),
          const SizedBox(height: 4),
          // The reason is on screen because a suggestion nobody can check is
          // an assertion, and this one takes money out of the month.
          Text(
            '${viewModel.wordsFor(debt.outstanding)} is ${openWord(debt.kind)}. '
            'Suggested because ${match.reason}.',
            style: SpendWiseType.body,
          ),
          if (debt.isPartlyPaid) ...[
            const SizedBox(height: 14),
            LoanShare(viewModel: viewModel, debt: debt),
          ],
          const SizedBox(height: 16),
          PrimaryAction(
            label: 'Record it against this loan',
            onPressed: () => debt_sheets.settleFromEntry(
              context,
              viewModel: viewModel,
              transaction: entry,
              debt: debt,
            ),
          ),
          if (others > 0)
            Center(
              child: TextButton(
                onPressed: () => debt_sheets.settleFromEntry(
                  context,
                  viewModel: viewModel,
                  transaction: entry,
                ),
                child: Text(
                  others == 1
                      ? 'One other loan also fits'
                      : '$others other loans also fit',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Why no loan is offered against a transfer, said only to somebody who has
/// one open: a refusal nobody can see looks the same as an oversight. It names
/// no loan, because the transfer has nothing to do with one.
String? transferRefusal(Iterable<DebtViewData> debts) =>
    debts.any((item) => !item.isSettled && item.outstanding.minorUnits > 0)
    ? 'Both sides are yours, so this cannot pay back a loan.'
    : null;

/// A bank alert cannot tell spending from lending, so this is the question
/// only the owner can answer. Folded, because most entries are none of these,
/// and offering only what the direction of the money allows.
class WhoseMoney extends StatelessWidget {
  const WhoseMoney({super.key, required this.viewModel, required this.entry});

  final SpendWiseViewModel viewModel;
  final TransactionViewData entry;

  @override
  Widget build(BuildContext context) {
    final incoming = entry.kind == TransactionKind.income;
    final repayable = debtsOpenTo(
      transaction: entry,
      debts: viewModel.uiDebts,
    ).isNotEmpty;
    return Disclosure(
      title: 'Whose money was this?',
      sub: 'Yours, unless you say otherwise',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final kind in debt_sheets.storiesFor(entry.kind))
            ChoiceLine(
              kind.title,
              onTap: () => debt_sheets.markAsLoan(
                context,
                viewModel: viewModel,
                transaction: entry,
                kind: kind,
              ),
            ),
          if (repayable)
            ChoiceLine(
              incoming
                  ? 'It is money coming back on a loan'
                  : 'It is money going back on a loan',
              onTap: () => debt_sheets.settleFromEntry(
                context,
                viewModel: viewModel,
                transaction: entry,
              ),
            ),
        ],
      ),
    );
  }
}

/// An answer that leads to a further question.
class ChoiceLine extends StatelessWidget {
  const ChoiceLine(this.label, {super.key, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Pressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        child: Row(
          children: [
            Expanded(child: Text(label, style: SpendWiseType.row)),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: SpendWiseColors.dim,
            ),
          ],
        ),
      ),
    ),
  );
}
