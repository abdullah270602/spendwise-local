import 'package:flutter/material.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/shape_kit.dart';
import '../dashboard/dashboard_screen.dart' show dayName;
import '../shell/spendwise_view_model.dart';
import '../transactions/transaction_details_screen.dart';
import 'spending_analytics.dart';

/// The entries a category's figure on Insights was added up from.
///
/// Not the Ledger filtered to a category: that spans every month there is,
/// and this list has to come to the figure that was just being read.
class CategoryEntriesScreen extends StatelessWidget {
  const CategoryEntriesScreen({
    super.key,
    required this.viewModel,
    required this.category,
    required this.resolution,
    required this.tone,
  });

  final SpendWiseViewModel viewModel;
  final String category;
  final AnalyticsResolution resolution;

  /// The category's own, as it was drawn on the screen this came from.
  final Color tone;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(category)),
    body: AnimatedBuilder(
      animation: viewModel,
      builder: (context, _) {
        // Asked again each time, so an entry recategorised from here leaves.
        final analytics = SpendingAnalytics.calculate(
          transactions: viewModel.transactions,
          resolution: resolution,
          category: category,
        );
        final entries = analytics.entriesFor(category, viewModel.transactions);
        final largest = entries.fold(
          1,
          (m, e) =>
              e.amount.minorUnits.abs() > m ? e.amount.minorUnits.abs() : m,
        );
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(
            SpendWiseTheme.gutter,
            4,
            SpendWiseTheme.gutter,
            32 + MediaQuery.viewPaddingOf(context).bottom,
          ),
          itemCount: entries.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Eyebrow('Spent, ${resolution.shortLabel.toLowerCase()}'),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: AnimatedMinor(
                        analytics.totalSpendingMinor,
                        cents: false,
                        duration: Motion.slow,
                        style: SpendWiseType.figure,
                      ),
                    ),
                  ],
                ),
              );
            }
            final item = entries[index - 1];
            final at = item.occurredAt.toLocal();
            return Builder(
              key: ValueKey(item.id),
              builder: (row) => RegisterRow(
                name: item.title,
                meta: [
                  resolution.cadence == 'day'
                      ? dayName(at)
                      : '${dayName(at)} ${at.year}',
                  if (item.accountName.isNotEmpty) item.accountName,
                ].join(' · '),
                amount: formatAmount(item.amount),
                amountColor: SpendWiseColors.spend,
                disc: tone,
                share: item.amount.minorUnits.abs() / largest,
                pending: !item.isReviewed,
                onTap: () => Navigator.push(
                  context,
                  growRoute(
                    row,
                    (_) => TransactionDetailsScreen(
                      viewModel: viewModel,
                      transaction: item,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    ),
  );
}
