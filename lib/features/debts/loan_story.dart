import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/now.dart';
import '../../app/currencies.dart';
import '../../app/failure_text.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../platform/document_bridge.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_sheets.dart';

/// What happened, as the owner would say it.
String moveWords(DebtViewData debt, DebtMoveViewData move) {
  if (debt.isTotal) return move.wentToThem ? 'You gave' : 'They gave';
  return switch ((debt.kind, move.began)) {
    (DebtKind.lent, true) => 'You lent',
    (DebtKind.lent, false) => 'Came back',
    (DebtKind.borrowed, true) => 'You borrowed',
    (DebtKind.borrowed, false) => 'You paid back',
    (DebtKind.holding, true) => 'Held for them',
    (DebtKind.holding, false) => 'You passed on',
  };
}

/// Every amount that moved on a loan and the day it did, the oldest first.
///
/// A loan nothing has happened to since says all of it at the top already, so
/// this is not there. A long one shows how it began and where it has got to.
class LoanStory extends StatefulWidget {
  const LoanStory({super.key, required this.viewModel, required this.debt});

  final SpendWiseViewModel viewModel;
  final DebtViewData debt;

  @override
  State<LoanStory> createState() => _LoanStoryState();
}

class _LoanStoryState extends State<LoanStory> {
  /// As many as leave the buttons under it in reach.
  static const _most = 6;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final moves = widget.debt.moves;
    if (moves.length < 2) return const SizedBox.shrink();
    final hidden = _all || moves.length <= _most ? 0 : moves.length - _most + 1;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: AnimatedSize(
        duration: Motion.of(context, Motion.base),
        curve: Motion.curve,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Eyebrow('What happened'),
            const SizedBox(height: 4),
            _row(moves.first),
            if (hidden > 0)
              TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerLeft,
                  foregroundColor: SpendWiseColors.fg,
                ),
                onPressed: () => setState(() => _all = true),
                child: Text('Show $hidden more'),
              ),
            for (final move in moves.skip(1 + hidden)) _row(move),
          ],
        ),
      ),
    );
  }

  Widget _row(DebtMoveViewData move) {
    final year = move.at.year == clockNow().year;
    final through = move.byHand ? 'Cash' : move.account;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(moveWords(widget.debt, move), style: SpendWiseType.row),
                  Text(
                    [
                      DateFormat(year ? 'd MMM' : 'd MMM yyyy').format(move.at),
                      ?through,
                    ].join(' · '),
                    style: SpendWiseType.meta,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .4,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  widget.viewModel.wordsFor(move.amount),
                  style: SpendWiseType.rowStrong,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The loan as a message to the other person, who is "you" in it.
///
/// It is for somebody else to read, so it has what passed between the two and
/// nothing of the owner's own: no account, no bank and no note.
String loanMessage(DebtViewData debt, {DateTime? now}) {
  String day(DateTime at) => DateFormat('d MMM yyyy').format(at);
  String line(DebtMoveViewData move) {
    final amount = formatMoney(move.amount);
    final words = debt.isTotal
        ? move.wentToThem
              ? 'I gave you $amount'
              : 'You gave me $amount'
        : switch ((debt.kind, move.began)) {
            (DebtKind.lent, true) => 'I lent you $amount',
            (DebtKind.lent, false) => 'You paid back $amount',
            (DebtKind.borrowed, true) => 'You lent me $amount',
            (DebtKind.borrowed, false) => 'I paid back $amount',
            (DebtKind.holding, true) => 'Held for you: $amount',
            (DebtKind.holding, false) => 'I passed on $amount',
          };
    return '${day(move.at)}: $words';
  }

  final left = formatMoney(debt.outstanding);
  final end = debt.outstanding.minorUnits == 0
      ? 'All settled.'
      : debt.isSettled
      ? '$left was written off.'
      : switch (debt.kind) {
          DebtKind.lent =>
            debt.isTotal ? 'You owe me $left' : 'Left to pay back: $left',
          DebtKind.borrowed =>
            debt.isTotal ? 'I owe you $left' : 'Left for me to pay back: $left',
          DebtKind.holding => 'Still with me: $left',
        };
  return [
    '${debt.counterparty}, as of ${day(now ?? clockNow())}',
    '',
    for (final move in debt.moves) line(move),
    '',
    end,
    // Held together on a screen by a space no other app looks for.
  ].join('\n').replaceAll('\u00a0', ' ');
}

/// Shows the message as it will be read, before it goes anywhere.
Future<void> shareLoan(BuildContext context, DebtViewData debt) =>
    showEntrySheet<void>(context, (_) => _ShareSheet(loanMessage(debt)));

class _ShareSheet extends StatefulWidget {
  const _ShareSheet(this.message);

  final String message;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  Timer? _said;
  String? _wrong;

  @override
  void dispose() {
    _said?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.message));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    setState(() {
      _said?.cancel();
      _said = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _said = null);
      });
    });
  }

  Future<void> _send() async {
    try {
      await const DocumentBridge().send(widget.message);
    } catch (error) {
      if (mounted) {
        setState(() => _wrong = failureText('Could not send it', error));
      }
    }
  }

  @override
  Widget build(BuildContext context) => EntrySheet(
    title: 'A message for them',
    detail: 'Your accounts and your note are not in it.',
    children: [
      // A sheet is the colour a panel would be, so this has one of its own.
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: SpendWiseColors.fg.withValues(alpha: .06),
          borderRadius: SpendWiseRadius.control,
        ),
        child: Text(
          widget.message,
          style: SpendWiseType.body.copyWith(color: SpendWiseColors.fg),
        ),
      ),
      const SizedBox(height: 20),
      PrimaryAction(label: _said == null ? 'Copy' : 'Copied', onPressed: _copy),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: TextButton(
          onPressed: _send,
          style: TextButton.styleFrom(foregroundColor: SpendWiseColors.fg),
          child: const Text('Send with another app'),
        ),
      ),
      if (_wrong case final words?) Text(words, style: SpendWiseType.meta),
    ],
  );
}
