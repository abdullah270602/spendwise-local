import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/currencies.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/manual_transaction_sheet.dart';

/// What the bank's own alerts say about [account]: one quiet line while the
/// two agree, and where they parted when they do not.
class BankLine extends StatelessWidget {
  const BankLine({
    super.key,
    required this.viewModel,
    required this.account,
    required this.check,
  });

  final SpendWiseViewModel viewModel;
  final AccountViewData account;
  final BankCheckViewData check;

  @override
  Widget build(BuildContext context) {
    final gap = check.gap;
    if (gap == null) {
      return SizedBox(
        width: double.infinity,
        child: Text(
          'Same as the bank, ${_when(check.at)}',
          style: SpendWiseType.body,
        ),
      );
    }
    final left = gap.missing.minorUnits < 0;
    final missing = _words(gap.missing.absolute);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'The bank said ${_words(check.said)}',
            style: SpendWiseType.rowStrong,
          ),
          const SizedBox(height: 3),
          Text(
            '$missing ${left ? 'left' : 'arrived'} between these two alerts, '
            'and there is no entry for it.',
            style: SpendWiseType.body,
          ),
          const SizedBox(height: 10),
          _row(
            context,
            gap.before.title,
            _at(gap.before.occurredAt),
            _words(_moved(gap.before), signed: true),
          ),
          _row(
            context,
            'Missing',
            _between(gap.before.occurredAt, gap.after.occurredAt),
            _words(gap.missing, signed: true),
            missing: true,
          ),
          _row(
            context,
            gap.after.title,
            _at(gap.after.occurredAt),
            _words(_moved(gap.after), signed: true),
          ),
          const SizedBox(height: 12),
          PrimaryAction(
            label: 'Add the missing $missing',
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              useSafeArea: true,
              builder: (_) => ManualTransactionSheet(
                viewModel: viewModel,
                startAmount: gap.missing.absolute,
                startKind: left
                    ? TransactionKind.expense
                    : TransactionKind.income,
                startAccountId: account.id,
                startAt: _middle(gap.before.occurredAt, gap.after.occurredAt),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Whole figures are said whole.
  String _words(MoneyViewData money, {bool signed = false}) =>
      viewModel.wordsFor(
        money,
        signed: signed,
        cents: money.majorUnits != money.majorUnits.truncateToDouble(),
      );

  /// What [item] did to this account.
  MoneyViewData _moved(TransactionViewData item) {
    final figure = item.figureIn(account.currency) ?? item.amount;
    final came =
        item.kind == TransactionKind.income || item.toAccountId == account.id;
    return MoneyViewData(
      came ? figure.minorUnits : -figure.minorUnits,
      currency: figure.currency,
    );
  }

  Widget _row(
    BuildContext context,
    String name,
    String when,
    String amount, {
    bool missing = false,
  }) {
    final color = missing ? SpendWiseColors.warning : null;
    final figure = Text(
      amount,
      style: SpendWiseType.rowStrong.copyWith(color: color),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: (missing ? SpendWiseType.rowStrong : SpendWiseType.row)
              .copyWith(color: color),
        ),
        const SizedBox(height: 2),
        Text(when, style: SpendWiseType.meta),
      ],
    );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        // Side by side the name would be a column of single letters.
        child: MediaQuery.textScalerOf(context).scale(1) > 1.3
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [words, figure],
              )
            : Row(
                children: [
                  Expanded(child: words),
                  const SizedBox(width: 12),
                  figure,
                ],
              ),
      ),
    );
  }

  static String _at(DateTime at) =>
      DateFormat('EEE d MMM, HH:mm').format(at.toLocal());

  static String _between(DateTime from, DateTime to) {
    final a = from.toLocal(), b = to.toLocal();
    if (DateUtils.isSameDay(a, b)) {
      return '${DateFormat('d MMM, HH:mm').format(a)} to '
          '${DateFormat('HH:mm').format(b)}';
    }
    final month = a.month == b.month && a.year == b.year;
    return '${DateFormat(month ? 'd' : 'd MMM').format(a)} to '
        '${DateFormat('d MMM').format(b)}';
  }

  /// So that it lands between the two when it is saved.
  static DateTime _middle(DateTime from, DateTime to) =>
      from.add(to.difference(from) ~/ 2).toLocal();

  static String _when(DateTime at) {
    final now = DateTime.now();
    final time = DateFormat('HH:mm').format(at);
    if (DateUtils.isSameDay(at, now)) return 'today $time';
    return DateFormat(at.year == now.year ? 'd MMM, HH:mm' : 'd MMM yyyy')
        .format(at);
  }
}
