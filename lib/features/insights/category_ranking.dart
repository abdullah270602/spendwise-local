import 'package:flutter/material.dart';

import '../../app/category_tones.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/money_figure.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'spending_analytics.dart';

/// Every category, largest first: its disc, its share and its amount.
///
/// Tapping one asks the rest of the screen about it. The others dim rather
/// than leave, because these amounts are the same whatever is being asked.
class CategoryRanking extends StatelessWidget {
  const CategoryRanking({
    super.key,
    required this.categories,
    required this.tones,
    required this.selected,
    required this.onSelect,
    this.marked,
    this.changes = const [],
    this.icons = false,
  });

  final List<CategoryAnalytics> categories;
  final CategoryTones tones;
  final String? selected;
  final ValueChanged<String?> onSelect;

  /// The currency, where it does not go without saying.
  final String? marked;

  /// The same categories against the period before, when that was asked for.
  /// It also holds the ones that stopped, which [categories] cannot.
  final List<CategoryAnalytics> changes;

  /// Headed by the category's icon rather than a disc of its share, under a
  /// picture that draws the shares and goes by the icons.
  final bool icons;

  @override
  Widget build(BuildContext context) {
    final change = {for (final item in changes) item.category: item};
    final largest = categories.isEmpty ? 0 : categories.first.amountMinor;
    return Column(
      children: [
        for (final item in [
          ...categories,
          ...changes.where((item) => item.isStopped),
        ])
          _RankedRow(
            key: ValueKey(item.category),
            name: item.category,
            meta: [
              if (item.amountMinor > 0) _share(item.fraction),
              if (change[item.category] case final moved?)
                changeInWords(moved, marked),
            ].join(' · '),
            minor: item.amountMinor,
            marked: marked,
            tone: tones.of(item.category),
            share: largest == 0 ? 0 : item.amountMinor / largest,
            icon: icons,
            selected: selected == item.category,
            dimmed: selected != null && selected != item.category,
            onTap: () =>
                onSelect(selected == item.category ? null : item.category),
          ),
      ],
    );
  }

  static String _share(double fraction) =>
      fraction < .01 ? 'Under 1%' : '${(fraction * 100).round()}%';
}

/// An amount with no sign, and with its currency where that is [marked].
String amountInWords(int minor, String? marked) => marked == null
    ? formatMinor(minor, cents: false)
    : formatMoney(MoneyViewData(minor.abs(), currency: marked), cents: false);

/// The large figure over anything Insights draws, with its [currency] where
/// there is more than one it could be.
class SpentFigure extends StatelessWidget {
  const SpentFigure(
    this.minor, {
    super.key,
    required this.currency,
    this.travel = Motion.slow,
  });

  final int minor;
  final String? currency;
  final Duration travel;

  @override
  Widget build(BuildContext context) => switch (currency) {
    final currency? => MoneyFigure(
      MoneyViewData(minor, currency: currency),
      cents: false,
      travel: travel,
      style: SpendWiseType.figure,
    ),
    null => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: AnimatedMinor(
        minor,
        cents: false,
        duration: travel,
        style: SpendWiseType.figure,
      ),
    ),
  };
}

/// "1,200 more", for a category set against the period before.
String changeInWords(CategoryAnalytics item, [String? marked]) {
  if (item.isNew) return 'new';
  if (item.isStopped) {
    return '${amountInWords(item.previousAmountMinor, marked)} before';
  }
  if (item.changeMinor == 0) return 'no change';
  return '${amountInWords(item.changeMinor, marked)} '
      '${item.changeMinor > 0 ? 'more' : 'less'}';
}

/// What changed on its own, for when the breakdown is one of the instruments
/// or is not drawn. Largest movement of money first.
class ChangeList extends StatelessWidget {
  const ChangeList({
    super.key,
    required this.changes,
    required this.tones,
    required this.selected,
    required this.onSelect,
    this.marked,
  });

  final List<CategoryAnalytics> changes;
  final CategoryTones tones;
  final String? selected;
  final ValueChanged<String?> onSelect;

  /// The currency, where it does not go without saying.
  final String? marked;

  @override
  Widget build(BuildContext context) {
    final widest = changes.isEmpty ? 0 : changes.first.changeMinor.abs();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Eyebrow('What changed'),
        const SizedBox(height: 8),
        for (final item in changes)
          _RankedRow(
            key: ValueKey(item.category),
            name: item.category,
            meta: changeInWords(item, marked),
            minor: item.amountMinor,
            marked: marked,
            tone: tones.of(item.category),
            share: widest == 0 ? 0 : item.changeMinor.abs() / widest,
            selected: selected == item.category,
            dimmed: selected != null && selected != item.category,
            onTap: () =>
                onSelect(selected == item.category ? null : item.category),
          ),
      ],
    );
  }
}

class _RankedRow extends StatelessWidget {
  const _RankedRow({
    super.key,
    required this.name,
    required this.meta,
    required this.minor,
    required this.marked,
    required this.tone,
    required this.share,
    this.icon = false,
    required this.selected,
    required this.dimmed,
    required this.onTap,
  });

  final String name;
  final String meta;
  final int minor;
  final String? marked;
  final Color tone;
  final double share;
  final bool icon;
  final bool selected;
  final bool dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Pressable(
      onTap: onTap,
      child: AnimatedOpacity(
        opacity: dimmed ? .38 : 1,
        duration: Motion.of(context, Motion.base),
        curve: Motion.curve,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              icon
                  ? CategoryMark(name, tone: tone, size: 32)
                  : Disc(color: tone, share: share, size: 32),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SpendWiseType.row,
                    ),
                    Text(meta, style: SpendWiseType.meta),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Half the page at most, so a long one shrinks before it leaves
              // no room for the name it belongs to.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width / 2,
                ),
                child: switch (marked) {
                  final currency? => MoneyFigure(
                    MoneyViewData(minor, currency: currency),
                    cents: false,
                    travel: Motion.slow,
                    style: SpendWiseType.rowStrong,
                  ),
                  null => FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AnimatedMinor(
                      minor,
                      cents: false,
                      duration: Motion.slow,
                      style: SpendWiseType.rowStrong,
                    ),
                  ),
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
