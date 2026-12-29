import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/money_text.dart';
import '../../domain/routing/account_router.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/spendwise_components.dart';
import '../shell/spendwise_view_model.dart';
import 'entry_parts.dart';

/// The alert behind the entry, exactly as it arrived.
class EntryEvidence extends StatelessWidget {
  const EntryEvidence({super.key, required this.entry});

  final TransactionViewData entry;

  @override
  Widget build(BuildContext context) {
    final items = entry.evidence;
    return Disclosure(
      title: 'Where this came from',
      sub: _summary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (entry.evidenceCount == 0)
            Text(
              'You typed this, so there is no alert behind it. Syncing leaves '
              'it exactly as it is.',
              style: SpendWiseType.body,
            )
          else if (items.isEmpty)
            Text(
              'The alert is no longer on file, so there is nothing to quote. '
              'The entry itself is unchanged.',
              style: SpendWiseType.body,
            )
          else ...[
            // Said before either alert is shown, because being charged twice
            // is the fear somebody opened this to check.
            if (items.length > 1) ...[
              Text(
                '${items.length} alerts, one movement. It is counted once, '
                'as ${formatMoney(entry.amount)}.',
                style: SpendWiseType.body,
              ),
              const SizedBox(height: 14),
            ],
            for (final (index, item) in items.indexed) ...[
              if (index > 0) const SizedBox(height: 18),
              _Alert(item: item),
            ],
          ],
        ],
      ),
    );
  }

  String get _summary {
    final count = entry.evidenceCount;
    if (count == 0) return 'You, by hand';
    final items = entry.evidence;
    final best = items.isEmpty
        ? null
        : items.map((item) => item.confidence).reduce((a, b) => a > b ? a : b);
    return [
      '$count alert${count == 1 ? '' : 's'}',
      // What the reader thought is history once somebody has overruled it,
      // and it stays visible: it is what explains the correction.
      if (best != null) 'read at ${(best * 100).round()}%',
      if (entry.isLocked && entry.debtId == null) 'answered by you',
    ].join(', ');
  }
}

class _Alert extends StatelessWidget {
  const _Alert({required this.item});

  final EvidenceViewData item;

  @override
  Widget build(BuildContext context) {
    final raw = [
      item.title,
      item.body,
    ].where((value) => value.isNotEmpty).join('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (raw.isNotEmpty) ...[
          // Verbatim: somebody comparing this with their messages app has to
          // find the same characters, so nothing is tidied or trimmed.
          SizedBox(
            width: double.infinity,
            child: Panel(
              child: Text(raw, style: SpendWiseType.row.copyWith(height: 1.45)),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Text(
          [
            item.sourceLabel,
            DateFormat('d MMM, HH:mm').format(item.observedAt.toLocal()),
          ].where((value) => value.isNotEmpty).join(', '),
          style: SpendWiseType.meta,
        ),
        Text(
          '${_state(item.state)}, ${(item.confidence * 100).round()}% sure',
          style: SpendWiseType.meta,
        ),
      ],
    );
  }

  static String _state(EvidenceState state) => switch (state) {
    EvidenceState.accepted => 'Counted',
    // "Duplicate" reads like an error to go and fix. It is corroboration.
    EvidenceState.duplicate => 'Same payment',
    EvidenceState.matched => 'One side of a transfer',
    EvidenceState.unparsed => 'Could not be read',
    EvidenceState.ignored => 'Not used',
  };
}

extension QuotedAlerts on TransactionViewData {
  /// The alerts behind it that still have words to show.
  Iterable<EvidenceViewData> get quoted => evidence.where(
    (item) => item.title.trim().isNotEmpty || item.body.trim().isNotEmpty,
  );
}

/// What an alert said, as plain words, with what the entry was made of bright
/// among them. A long one is cut at four lines until it is touched.
class AlertWords extends StatefulWidget {
  const AlertWords({super.key, required this.entry, required this.alert});

  final TransactionViewData entry;
  final EvidenceViewData alert;

  @override
  State<AlertWords> createState() => _AlertWordsState();
}

class _AlertWordsState extends State<AlertWords> {
  static const _few = 4;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final alert = widget.alert;
    final source = alert.sourceLabel.trim();
    final title = alert.title.trim(), body = alert.body.trim();
    final said = [
      // Named above already, or run into the words that follow it.
      if (title.isNotEmpty &&
          title.toLowerCase() != source.toLowerCase() &&
          !body.startsWith(title))
        title,
      body.isEmpty ? title : body,
    ].join('\n');
    final style = SpendWiseType.row.copyWith(
      height: 1.45,
      fontWeight: FontWeight.w400,
      color: SpendWiseColors.dim,
    );
    final words = TextSpan(style: style, children: _spans(said));
    return LayoutBuilder(
      builder: (context, space) {
        final whole = TextPainter(
          text: words,
          maxLines: _few,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: space.maxWidth);
        final long = whole.didExceedMaxLines;
        whole.dispose();
        final column = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${source.isEmpty ? 'The bank' : source} wrote',
                    style: SpendWiseType.meta,
                  ),
                ),
                if (long)
                  AnimatedRotation(
                    turns: _all ? .5 : 0,
                    duration: Motion.of(context, Motion.base),
                    curve: Motion.curve,
                    child: const ChangeMark(),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            AnimatedSize(
              duration: Motion.of(context, Motion.base),
              curve: Motion.curve,
              alignment: Alignment.topLeft,
              child: Text.rich(
                words,
                maxLines: _all ? null : _few,
                overflow: _all ? null : TextOverflow.ellipsis,
              ),
            ),
          ],
        );
        return long
            ? Semantics(
                button: true,
                expanded: _all,
                child: Pressable(
                  onTap: () => setState(() => _all = !_all),
                  child: column,
                ),
              )
            : column;
      },
    );
  }

  List<TextSpan> _spans(String said) {
    final strong = TextStyle(
      color: SpendWiseColors.fg,
      fontWeight: FontWeight.w600,
    );
    final spans = <TextSpan>[];
    var at = 0;
    for (final (start, end) in usedIn(said, widget.entry)) {
      if (end <= at) continue;
      final from = start < at ? at : start;
      spans
        ..add(TextSpan(text: said.substring(at, from)))
        ..add(TextSpan(text: said.substring(from, end), style: strong));
      at = end;
    }
    return spans..add(TextSpan(text: said.substring(at)));
  }
}

/// Where in [said] the figure, the name and the account numbers stand that
/// [entry] was made of, first to last.
List<(int, int)> usedIn(String said, TransactionViewData entry) {
  final figures = [entry.amount, ?entry.other];
  final name = entry.title.trim().split(RegExp(r'\s+')).map(RegExp.escape);
  return [
    for (final found in MoneyTextReader(
      currencies: {for (final it in figures) it.currency},
    ).findAll(said))
      if (figures.any(
        (it) =>
            it.currency == found.money.currency &&
            it.minorUnits.abs() == found.money.minorUnits.abs(),
      ))
        (found.start, found.end),
    if (entry.title.trim().isNotEmpty)
      for (final match in RegExp(
        '(?<![A-Za-z0-9])${name.join(r'\s+')}(?![A-Za-z0-9])',
        caseSensitive: false,
      ).allMatches(said))
        (match.start, match.end),
    ...AccountRouter.numbersIn(said),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
}
