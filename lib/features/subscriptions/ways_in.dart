import 'package:flutter/material.dart';

import '../../app/category_tones.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/glaze_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'renewals.dart';
import 'subscription_screen.dart';
import 'subscriptions_screen.dart';

/// Home's line, there only when something renews within the week.
class RenewsSoon extends StatelessWidget {
  const RenewsSoon({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final today = renewalToday();
    final next = nextRenewal(subscriptionsOf(viewModel), today);
    if (next == null || daysUntil(next.$1, today) > 7) {
      return const SizedBox.shrink();
    }
    final (at, items) = next;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        10,
        SpendWiseTheme.gutter,
        0,
      ),
      child: _Line(
        name: namesOf(items),
        tail: renewsWhen(items, at, today),
        onTap: (row) => Navigator.push(
          row,
          MaterialPageRoute<void>(
            builder: (_) => SubscriptionsScreen(viewModel: viewModel),
          ),
        ),
      ),
    );
  }
}

/// On an entry: the subscription it is a payment of, and the way to it.
class PartOfSubscription extends StatelessWidget {
  const PartOfSubscription({
    super.key,
    required this.viewModel,
    required this.entryId,
  });

  final SpendWiseViewModel viewModel;
  final String entryId;

  @override
  Widget build(BuildContext context) {
    final item = subscriptionsOf(viewModel)
        .where((item) => item.sure && item.charges.any((c) => c.id == entryId))
        .firstOrNull;
    if (item == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: _Line(
        name: 'Subscription',
        tail: switch (standing(item, renewalToday())) {
          final said => '${said[0].toLowerCase()}${said.substring(1)}',
        },
        onTap: (row) => Navigator.push(
          row,
          growRoute<void>(
            row,
            (_) => SubscriptionScreen(viewModel: viewModel, item: item),
          ),
        ),
      ),
    );
  }
}

/// One line that goes somewhere: a name in ink, the rest quiet.
class _Line extends StatelessWidget {
  const _Line({required this.name, required this.tail, required this.onTap});

  final String name;
  final String tail;
  final ValueChanged<BuildContext> onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Pressable(
      onTap: () => onTap(context),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$name ',
                  style: SpendWiseType.rowStrong.copyWith(
                    color: SpendWiseColors.fg,
                  ),
                ),
                TextSpan(text: tail, style: SpendWiseType.body),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Insights' row: how many there are, what they come to, and the way in.
class SubscriptionsDoor extends StatelessWidget {
  const SubscriptionsDoor({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  static const _category = 'Subscriptions & digital services';

  @override
  Widget build(BuildContext context) {
    final all = subscriptionsOf(viewModel);
    final kept = all.where(isKept).toList();
    final guesses = all.where((item) => !item.sure).length;
    final home = homeCurrency(viewModel);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Pressable(
          onTap: () => Navigator.push(
            context,
            growRoute<void>(
              context,
              (_) => SubscriptionsScreen(viewModel: viewModel),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                CategoryMark(
                  _category,
                  size: 32,
                  tone: viewModel.tonesFor([_category]).of(_category),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Subscriptions', style: SpendWiseType.row),
                      const SizedBox(height: 1),
                      Text(
                        kept.isNotEmpty
                            ? '${costWords(costAMonth(kept, home), home)} '
                                  'a month'
                            : guesses > 0
                            ? '$guesses to confirm'
                            : 'None found yet',
                        style: SpendWiseType.meta,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: SpendWiseColors.dim,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
