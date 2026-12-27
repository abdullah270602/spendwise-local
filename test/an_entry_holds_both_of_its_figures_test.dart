import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';
import 'package:spendwise/widgets/shape_kit.dart';

import 'support/foreign.dart';
import 'support/money.dart';

/// An entry in two currencies: what was charged and what it cost, or what left
/// one account and what arrived in another. Each figure stands where it can be
/// checked, and is the way to put itself right.
void main() {
  setUpAll(loadLetters);

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger,
    String id, {
    double text = 1,
  }) => pumpScreen(
    tester,
    ledger,
    (model) => TransactionDetailsScreen(
      viewModel: model,
      transaction: entryOf(model, id),
    ),
    text: text,
  );

  Finder says(String words) => find.textContaining(joined(words));

  testWidgets('waiting, it says why and asks; undone, it asks again', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = purse();
    final id = charge(ledger, bank, 2000);
    final model = await open(tester, ledger, id);
    expect(find.text(joined('−USD 20')), findsOneWidget);
    expect(
      find.text('Not counted yet. Add what it took from Everyday Bank.'),
      findsOneWidget,
    );
    expect(find.text('Balance'), findsNothing);

    await tester.touch(find.text('Add cost'));
    await tester.enterText(find.byType(TextField), '5600');
    await tester.pumpAndSettle();
    await tester.touch(says('Count PKR 5,600'));
    expect(find.text(joined('−PKR 5,600')), findsOneWidget);
    expect(find.text(joined('USD 20')), findsOneWidget);
    expect(find.text('98,500'), findsOneWidget);
    expect(find.text('92,900'), findsOneWidget);
    expect(
      says('Works out at PKR 280 per USD, with any fee and tax in it.'),
      findsOneWidget,
    );
    expect(says('Not counted yet'), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(model.moneyOf(entryOf(model, id)).state, CostState.waiting);
    expect(find.text('Add cost'), findsOneWidget);
  });

  testWidgets('an exchange holds both sides, and either can be changed', (
    tester,
  ) async {
    final (:ledger, :bank, :wallet) = purse(wallet: true);
    final id = charge(ledger, bank, 10000, to: wallet);
    ledger.priceTransaction(id, const Money(minorUnits: 2800000));
    final model = await open(tester, ledger, id);
    expect(find.text('Exchange'), findsOneWidget);
    for (final word in ['Left', 'From', 'Arrived', 'To']) {
      expect(find.text(word), findsOneWidget);
    }
    double top(String word) => tester.getTopLeft(find.text(word)).dy;
    expect(top('Left'), lessThan(top('From')));
    expect(top('From'), lessThan(top('Arrived')));
    expect(top('Arrived'), lessThan(top('To')));
    expect(find.text('70,500'), findsOneWidget);
    expect(find.text(joined('USD 2,500')), findsOneWidget);
    expect(
      says(
        'Not spent and not earned. It is still yours, in dollars. '
        'Works out at PKR 280 per USD.',
      ),
      findsOneWidget,
    );

    await tester.touch(find.text(joined('USD 100')).last);
    expect(find.text('What arrived in\nSample Wallet?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '98');
    await tester.pumpAndSettle();
    await tester.touch(says('Change it to USD 98'));
    expect(model.accounts.last.balance.minorUnits, 249800);
    expect(model.accounts.first.balance.minorUnits, 7050000);
    expect(find.text('Amount changed'), findsOneWidget);
  });

  testWidgets('a move whose other side is not known asks for it', (
    tester,
  ) async {
    final (:ledger, :bank, :wallet) = purse(wallet: true);
    final id = charge(ledger, wallet!, 50000, to: bank);
    await open(tester, ledger, id);
    expect(
      find.text('Not counted yet. Add what arrived in Everyday Bank.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(PrimaryAction, 'Add amount'), findsOneWidget);
    // What left is known and moved its account; what arrived has not.
    expect(find.text(joined('USD 1,900')), findsOneWidget);
    expect(find.text('Balance'), findsOneWidget);
  });

  testWidgets('two halves are joined into one exchange, and parted again', (
    tester,
  ) async {
    final (:ledger, :bank, :wallet) = purse(wallet: true);
    final out = charge(ledger, bank, 2800000, currency: 'PKR', name: 'A LOAD');
    charge(
      ledger,
      wallet!,
      10000,
      name: 'ADDED FUNDS',
      kind: TransactionKind.income,
    );
    final model = await open(tester, ledger, out);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Join with another entry'));
    await tester.pumpAndSettle();
    await tester.touch(find.text('ADDED FUNDS'));
    expect(model.transactions, hasLength(1));
    expect(model.transactions.single.between, (from: 'PKR', to: 'USD'));
    expect(find.text('Exchange'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(model.transactions, hasLength(2));
    expect(find.text('A LOAD'), findsOneWidget);
  });

  testWidgets('put on an account in another currency, it waits', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = purse(wallet: true);
    final id = charge(ledger, bank, 560000, currency: 'PKR');
    final model = await open(tester, ledger, id);
    await tester.touch(find.text('Everyday Bank'));
    expect(find.text(joined('USD 2,400')), findsOneWidget);
    await tester.tap(find.text('Sample Wallet'));
    await tester.pumpAndSettle();
    expect(find.text(joined('−PKR 5,600')), findsOneWidget);
    expect(says('Add what it took from Sample Wallet.'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(model.moneyOf(entryOf(model, id)).state, CostState.counted);
    expect(model.accounts.first.balance.minorUnits, 9290000);
  });

  testWidgets('every state fits at twice the text, with long amounts', (
    tester,
  ) async {
    for (final still in [false, true]) {
      final (:ledger, :bank, :wallet) = purse(wallet: true);
      final waiting = charge(ledger, bank, 1234550);
      final answered = charge(ledger, bank, 1234550);
      ledger.priceTransaction(answered, const Money(minorUnits: 1234567800));
      final moved = charge(ledger, bank, 1234550, to: wallet);
      ledger.priceTransaction(moved, const Money(minorUnits: 1234567800));
      for (final id in [waiting, answered, moved]) {
        await pumpScreen(
          tester,
          ledger,
          (model) => TransactionDetailsScreen(
            viewModel: model,
            transaction: entryOf(model, id),
          ),
          text: 2,
          still: still,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
