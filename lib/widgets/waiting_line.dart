import 'package:flutter/material.dart';

import '../app/money_words.dart';
import '../app/theme.dart';
import '../features/shell/spendwise_view_model.dart';
import 'glaze_kit.dart';
import 'money_figure.dart';

/// What answers a figure that is missing: what a payment cost, or what a move
/// brought.
String addWords(TransactionViewData entry) =>
    entry.kind == TransactionKind.transfer ? 'Add amount' : 'Add cost';

/// The words that ask for a missing figure, wherever they stand.
TextStyle get addStyle => SpendWiseType.rowStrong.copyWith(
  fontSize: 14.5,
  color: SpendWiseColors.warning,
);

/// The one line that says a balance or a month leaves something out, and is
/// the way to put it right.
///
/// [waiting] is never empty: a line saying that nothing waits is not shown.
class WaitingLine extends StatelessWidget {
  const WaitingLine({super.key, required this.waiting, required this.onTap});

  final List<TransactionViewData> waiting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strong = SpendWiseType.rowStrong.copyWith(color: SpendWiseColors.fg);
    final one = waiting.length == 1;
    final kinds = {for (final entry in waiting) addWords(entry)};
    // A move that waits is not a payment, and has no cost to give.
    final action = kinds.length == 1 ? kinds.first : 'Add amount';
    final money = waiting.first.amount.absolute;
    final many =
        '${waiting.length} '
        '${kinds.length > 1
            ? 'entries'
            : action == 'Add cost'
            ? 'payments'
            : 'amounts'}';
    final tail = one ? ' is not counted yet' : ' are not counted yet';
    final said = Text.rich(
      TextSpan(
        children: [
          if (one)
            moneySpan(money, style: strong)
          else
            TextSpan(text: many, style: strong),
          TextSpan(text: tail),
        ],
      ),
      style: SpendWiseType.body,
    );
    // Side by side the sentence would be a column of single words.
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Semantics(
      button: true,
      label: spoken('${one ? formatMoney(money) : many}$tail. $action'),
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          child: large
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    said,
                    Text(action, style: addStyle),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: said),
                    const SizedBox(width: 14),
                    Text(action, style: addStyle),
                  ],
                ),
        ),
      ),
    );
  }
}
