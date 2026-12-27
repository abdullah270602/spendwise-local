import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

import 'support/three_currencies.dart';

/// The charge stays beside its cost now, so an undo that stated the charge
/// again would have left the cost where it was and said it was gone.
void main() {
  testWidgets('a cost entered on the entry can be taken back', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final ledger = threeCurrencies(only: ['PKR']);
    final id = ledger.addManualTransaction(
      kind: domain.TransactionKind.expense,
      amountMinor: 2000,
      currency: 'USD',
      occurredAt: DateTime(2026, 11, 10),
      accountId: ledger.snapshot().accounts.first.id,
      description: 'A SHOP ABROAD',
    );
    final model = SpendWiseController.forTests(ledger);
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: TransactionDetailsScreen(
          viewModel: model,
          transaction: model.transactions.firstWhere((item) => item.id == id),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Enter what it cost in PKR'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '5600');
    await tester.tap(find.text('Change the amount').last);
    await tester.pumpAndSettle();
    CostState state() => model
        .moneyOf(model.transactions.firstWhere((item) => item.id == id))
        .state;
    expect(state(), CostState.answered);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(state(), CostState.waiting);
  });
}
