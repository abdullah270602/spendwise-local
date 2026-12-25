import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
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
        Disclosure(
          title: 'How it was read',
          sub:
              '${_state(item.state)}, ${(item.confidence * 100).round()}% sure',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (item.packageName.isNotEmpty)
                _Detail('From', item.packageName),
              _Detail('Reader', item.parserId),
              if (item.ruleId.isNotEmpty) _Detail('Rule', item.ruleId),
              if (item.reasons.isNotEmpty)
                _Detail(
                  'Because',
                  item.reasons
                      .map((reason) => reason.replaceAll('_', ' '))
                      .join(', '),
                ),
            ],
          ),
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

class _Detail extends StatelessWidget {
  const _Detail(this.label, this.value);

  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: SpendWiseType.meta),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: SpendWiseType.meta.copyWith(color: SpendWiseColors.fg),
          ),
        ),
      ],
    ),
  );
}
