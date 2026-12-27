import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/category_tones.dart';
import '../../app/currencies.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';

/// What the ledger is narrowed to. Everything null is not narrowed at all.
typedef LedgerFilter = ({
  TransactionKind? kind,
  String? accountId,
  String? category,

  /// Only what nobody has said the cost of.
  bool waiting,
});

const noFilter = (kind: null, accountId: null, category: null, waiting: false);

/// What everything nobody has said the cost of is called.
const waitingWords = 'Not counted yet';

String kindWords(TransactionKind kind) => switch (kind) {
  TransactionKind.expense => 'Money out',
  TransactionKind.income => 'Money in',
  TransactionKind.transfer => 'Transfers',
};

Future<T?> _sheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: builder,
    );

/// Which month to show, or all of them: `month` is null for all. The future
/// itself is null when the sheet was dismissed.
Future<({DateTime? month})?> pickLedgerMonth(
  BuildContext context, {
  required DateTime? current,
  required DateTime first,
}) => _sheet(context, (context) {
  final now = DateTime.now();
  Widget cell(String label, {required DateTime? month}) {
    final selected = month == current;
    final open =
        month == null || (!month.isBefore(first) && !month.isAfter(now));
    return Semantics(
      button: open,
      selected: selected,
      child: Pressable(
        onTap: open ? () => Navigator.pop(context, (month: month)) : null,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: SpendWiseColors.fg.withValues(
              alpha: selected
                  ? 1
                  : month == null
                  ? .06
                  : 0,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: SpendWiseType.row.copyWith(
                color: selected
                    ? SpendWiseColors.bg
                    : open
                    ? SpendWiseColors.fg
                    : SpendWiseColors.edge,
              ),
            ),
          ),
        ),
      ),
    );
  }

  return SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        0,
        SpendWiseTheme.gutter,
        20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          cell('All months', month: null),
          for (var year = now.year; year >= first.year; year--) ...[
            const SizedBox(height: 18),
            Eyebrow('$year'),
            const SizedBox(height: 6),
            for (var row = 0; row < 3; row++)
              Row(
                children: [
                  for (var column = 1; column <= 4; column++)
                    Expanded(
                      child: cell(
                        DateFormat('MMM')
                            .format(DateTime(year, row * 4 + column)),
                        month: DateTime(year, row * 4 + column),
                      ),
                    ),
                ],
              ),
          ],
        ],
      ),
    ),
  );
});

/// Every way to narrow the ledger, in one sheet. The button counts what is
/// about to be shown, so nothing is applied blind.
Future<LedgerFilter?> pickLedgerFilter(
  BuildContext context, {
  required SpendWiseViewModel viewModel,
  required LedgerFilter current,
  required int Function(LedgerFilter) count,
}) {
  var draft = current;
  final categories =
      viewModel.transactions.map((item) => item.category).toSet().toList()
        ..sort();
  final tones = viewModel.tonesFor(categories);
  return _sheet(
    context,
    (context) => StatefulBuilder(
      builder: (context, refresh) {
        Widget choice(
          String label, {
          required bool selected,
          required LedgerFilter then,
          Color? tone,
        }) => ChoiceChip(
          showCheckmark: false,
          selected: selected,
          onSelected: (_) => refresh(() => draft = then),
          backgroundColor: SpendWiseColors.fg.withValues(alpha: .06),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (tone != null) ...[
                Disc(color: tone, size: 14),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: SpendWiseType.eyebrow.copyWith(
                    color: selected ? SpendWiseColors.bg : SpendWiseColors.fg,
                  ),
                ),
              ),
            ],
          ),
        );

        Widget group(String title, List<Widget> choices) => Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Eyebrow(title),
              const SizedBox(height: 4),
              Wrap(spacing: 8, children: choices),
            ],
          ),
        );

        final found = count(draft);
        return SafeArea(
          minimum: const EdgeInsets.only(bottom: 16),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SpendWiseTheme.gutter,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('Show only', style: SpendWiseType.title),
                    ),
                    AnimatedOpacity(
                      opacity: draft == noFilter ? 0 : 1,
                      duration: Motion.of(context, Motion.quick),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          alignment: Alignment.centerRight,
                        ),
                        onPressed: draft == noFilter
                            ? null
                            : () => refresh(() => draft = noFilter),
                        child: const Text('Clear'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        group('Kind', [
                          for (final kind in TransactionKind.values)
                            choice(
                              kindWords(kind),
                              selected: draft.kind == kind,
                              then: (
                                kind: draft.kind == kind ? null : kind,
                                accountId: draft.accountId,
                                category: draft.category,
                                waiting: draft.waiting,
                              ),
                            ),
                          if (draft.waiting ||
                              viewModel.waitingEntries().isNotEmpty)
                            choice(
                              waitingWords,
                              selected: draft.waiting,
                              then: (
                                kind: draft.kind,
                                accountId: draft.accountId,
                                category: draft.category,
                                waiting: !draft.waiting,
                              ),
                            ),
                        ]),
                        group('Account', [
                          for (final account in viewModel.accounts)
                            choice(
                              account.name,
                              selected: draft.accountId == account.id,
                              then: (
                                kind: draft.kind,
                                accountId: draft.accountId == account.id
                                    ? null
                                    : account.id,
                                category: draft.category,
                                waiting: draft.waiting,
                              ),
                            ),
                        ]),
                        if (categories.isNotEmpty)
                          group('Category', [
                            for (final category in categories)
                              choice(
                                category,
                                tone: tones.of(category),
                                selected: draft.category == category,
                                then: (
                                  kind: draft.kind,
                                  accountId: draft.accountId,
                                  category: draft.category == category
                                      ? null
                                      : category,
                                  waiting: draft.waiting,
                                ),
                              ),
                          ]),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                PrimaryAction(
                  label: draft == noFilter
                      ? 'Show everything'
                      : found == 1
                      ? 'Show 1 entry'
                      : 'Show $found entries',
                  onPressed: () => Navigator.pop(context, draft),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
