import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';

/// One thing SpendWise read out of one alert.
@immutable
class AlertMark {
  const AlertMark({
    required this.text,
    required this.reads,
    required this.tone,
  });

  /// The exact run of characters in the alert body.
  final String text;

  /// What it became.
  final String reads;

  final Color tone;
}

/// A worked example: a notification on one side, the ledger row it becomes on
/// the other, and the parts of the text that produced it marked in place.
@immutable
class AlertExample {
  const AlertExample({
    required this.sourceLabel,
    required this.body,
    required this.marks,
    required this.name,
    required this.meta,
    required this.amount,
    required this.tone,
    this.ignored,
    this.title,
  });

  final String sourceLabel;
  final String? title;
  final String body;
  final List<AlertMark> marks;

  /// The row as it lands in the ledger.
  final String name;
  final String meta;
  final String amount;
  final Color tone;

  /// The trap in this particular shape of alert, if it has one. Naming what
  /// was deliberately not read teaches more than naming what was.
  final String? ignored;

  /// The everyday case: a card purchase, where the merchant is buried in the
  /// middle of the sentence and a second, larger figure sits right beside the
  /// one that matters.
  static AlertExample get purchase => AlertExample(
    sourceLabel: 'Bank alert',
    body:
        'PKR 2,450.00 debited from A/C ****4821 at VALLEY MART on 06-SEP. '
        'Avl Bal PKR 61,300.00',
    marks: [
      AlertMark(
        text: 'PKR 2,450.00',
        reads: 'the amount',
        tone: SpendWiseColors.spend,
      ),
      AlertMark(
        text: 'VALLEY MART',
        reads: 'who it went to',
        tone: SpendWiseColors.fg,
      ),
      AlertMark(
        text: '****4821',
        reads: 'which account',
        tone: SpendWiseColors.mine,
      ),
    ],
    ignored: 'Avl Bal PKR 61,300.00 is your balance, not what you spent.',
    name: 'Valley Mart',
    meta: 'Groceries · Everyday account',
    amount: '−2,450.00',
    tone: SpendWiseColors.spend,
  );

  /// Money arriving, which most apps get backwards at least once.
  static AlertExample get received => AlertExample(
    sourceLabel: 'Bank alert',
    body:
        'PKR 85,000.00 credited to your account ****4821 from ACME TRADING CO '
        'via IBFT. Ref 918273645.',
    marks: [
      AlertMark(
        text: 'PKR 85,000.00',
        reads: 'the amount',
        tone: SpendWiseColors.keep,
      ),
      AlertMark(
        text: 'credited',
        reads: 'money coming in',
        tone: SpendWiseColors.keep,
      ),
      AlertMark(
        text: 'ACME TRADING CO',
        reads: 'who sent it',
        tone: SpendWiseColors.fg,
      ),
    ],
    name: 'Acme Trading Co',
    meta: 'Income · Everyday account',
    amount: '+85,000.00',
    tone: SpendWiseColors.keep,
  );

  /// The one that is neither income nor spending: your own money, moved.
  static AlertExample get ownTransfer => AlertExample(
    sourceLabel: 'Bank alert',
    body:
        'PKR 20,000.00 transferred from A/C ****4821 to YOUR OWN NAME '
        'A/C ****9036. Ref 552310889.',
    marks: [
      AlertMark(
        text: 'YOUR OWN NAME',
        reads: 'a name you told us is yours',
        tone: SpendWiseColors.mine,
      ),
      AlertMark(
        text: '****9036',
        reads: 'an account you already have',
        tone: SpendWiseColors.mine,
      ),
    ],
    ignored:
        'Nothing was earned or spent here, so it changes no total. It only '
        'moves.',
    name: 'To Savings',
    meta: 'Between your accounts',
    amount: '20,000.00',
    tone: SpendWiseColors.mine,
  );
}

/// The alert as it arrived, and the line it became.
class AlertDemo extends StatelessWidget {
  const AlertDemo({super.key, required this.example, this.compact = false});

  final AlertExample example;

  /// The message and the line, and nothing in between. For onboarding, where
  /// the colours have to say on their own which words became what.
  final bool compact;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(example.sourceLabel, style: SpendWiseType.eyebrow),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(children: _spans(example)),
          style: SpendWiseType.body,
        ),
        if (!compact) ...[
          const SizedBox(height: 14),
          for (final mark in example.marks)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: mark.text,
                      style: TextStyle(
                        color: mark.tone,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextSpan(text: '  ${mark.reads}'),
                  ],
                ),
                style: SpendWiseType.meta,
              ),
            ),
          if (example.ignored case final note?) ...[
            const SizedBox(height: 8),
            Text(note, style: SpendWiseType.meta),
          ],
        ],
        const SizedBox(height: 20),
        const Eyebrow('In your ledger'),
        const SizedBox(height: 2),
        RegisterRow(
          name: example.name,
          meta: example.meta,
          amount: example.amount,
          amountColor: example.tone,
          ownTransfer: example.tone == SpendWiseColors.mine,
          mark: CategoryMark(
            example.tone == SpendWiseColors.mine
                ? 'Transfer'
                : example.tone == SpendWiseColors.keep
                ? 'Income'
                : 'Groceries',
            tone: example.tone,
          ),
        ),
      ],
    ),
  );

  /// Colours the exact runs of text that produced each reading, so the claim
  /// is checkable against the alert rather than merely asserted beside it.
  static List<InlineSpan> _spans(AlertExample example) {
    final body = example.body;
    final hits = <({int start, int end, AlertMark mark})>[];
    for (final mark in example.marks) {
      final at = body.indexOf(mark.text);
      if (at < 0) continue;
      final end = at + mark.text.length;
      // Skip a mark that would overlap one already placed: two underlines on
      // the same characters would just look like a rendering bug.
      if (hits.any((hit) => at < hit.end && hit.start < end)) continue;
      hits.add((start: at, end: end, mark: mark));
    }
    hits.sort((a, b) => a.start.compareTo(b.start));

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final hit in hits) {
      if (hit.start > cursor) {
        spans.add(TextSpan(text: body.substring(cursor, hit.start)));
      }
      spans.add(
        TextSpan(
          text: body.substring(hit.start, hit.end),
          style: TextStyle(color: hit.mark.tone, fontWeight: FontWeight.w600),
        ),
      );
      cursor = hit.end;
    }
    if (cursor < body.length) {
      spans.add(TextSpan(text: body.substring(cursor)));
    }
    return spans;
  }
}
