import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/review/alert_card.dart';
import 'package:spendwise/features/review/review_inbox_screen.dart';
import 'package:spendwise/features/review/review_rules.dart';
import 'package:spendwise/features/transactions/cost_sheet.dart';
import 'package:spendwise/widgets/shape_kit.dart';

import 'support/foreign.dart';
import 'support/money.dart';

/// A payment nobody knows the cost of is a question like any other: one for
/// each, counted wherever Review is, and never put twice about one entry.
void main() {
  setUpAll(loadLetters);

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger, {
    double text = 1,
  }) => pumpScreen(
    tester,
    ledger,
    (model) => ReviewPage(viewModel: model),
    text: text,
  );

  Finder says(String words) => find.textContaining(joined(words));

  testWidgets('the answer is given there, and the next one is asked', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = purse();
    charge(ledger, bank, 90000, currency: 'PKR');
    charge(ledger, bank, 900, name: 'SECOND SHOP');
    charge(ledger, bank, 2000, name: 'FIRST SHOP', at: DateTime.now());
    final model = await open(tester, ledger);
    expect(reviewRulesFor(model), hasLength(2));
    expect(find.text('2 questions'), findsOneWidget);
    expect(find.text('1 payment in another currency'), findsOneWidget);
    expect(find.text(joined('What did this\nUSD 20 cost?')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertCard),
        matching: find.text(joined('−USD 20')),
      ),
      findsOneWidget,
    );
    expect(says('took from Everyday Bank, so it is'), findsOneWidget);

    await tester.tap(find.text('Add cost'));
    await tester.pumpAndSettle();
    expect(find.byType(CostSheet), findsOneWidget);
    await tester.enterText(find.byType(TextField), '5600');
    await tester.pumpAndSettle();
    await tester.touch(says('Count PKR 5,600'));
    expect(find.text('1 question'), findsOneWidget);
    expect(find.text(joined('What did this\nUSD 9 cost?')), findsOneWidget);
    expect(model.accounts.first.balance.minorUnits, 9200000);

    // Taking it back asks it again.
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(reviewRulesFor(model), hasLength(2));
    expect(find.text(joined('What did this\nUSD 20 cost?')), findsOneWidget);
  });

  testWidgets('not knowing takes it out of Review for good, and only there', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = purse();
    charge(ledger, bank, 900);
    final kept = charge(ledger, bank, 2000, at: DateTime.now());
    final model = await open(tester, ledger);
    await tester.tap(find.text('I don’t know yet'));
    await tester.pumpAndSettle();
    expect(find.text(joined('What did this\nUSD 9 cost?')), findsOneWidget);
    await tester.tap(find.text('I don’t know yet'));
    await tester.pumpAndSettle();
    expect(find.byType(RestState), findsOneWidget);

    // The app opened again tomorrow.
    final later = SpendWiseController.forTests(ledger);
    addTearDown(later.dispose);
    expect(reviewRulesFor(later), isEmpty);
    expect(later.waitingEntries(), hasLength(2));
    expect(model.moneyOf(entryOf(model, kept)).state.name, 'waiting');
  });

  testWidgets('it fits at any size of text, with a long name and amount', (
    tester,
  ) async {
    for (final text in [1.0, 1.3, 2.0]) {
      final (:ledger, :bank, wallet: _) = purse();
      charge(ledger, bank, 1234567850, name: 'A SHOP WITH A VERY LONG NAME');
      await open(tester, ledger, text: text);
      expect(tester.takeException(), isNull, reason: 'at $text');
      final button = tester.getSize(find.text('Add cost'));
      expect(button.height, greaterThan(0));
      await tester.pumpWidget(const SizedBox());
    }
  });
}
