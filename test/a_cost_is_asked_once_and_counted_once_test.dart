import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:spendwise/features/transactions/cost_sheet.dart';
import 'package:spendwise/widgets/shape_kit.dart';

import 'support/foreign.dart';
import 'support/money.dart';

/// What a payment in another currency came to is asked for by one sheet, and
/// that sheet never lets the same money be counted twice without asking.
void main() {
  setUpAll(loadLetters);

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger,
    String id, {
    String? currency,
    double text = 1,
  }) async {
    final model = await pumpScreen(
      tester,
      ledger,
      (model) => Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              askCost(context, model, entryOf(model, id), currency: currency),
          child: const Text('open'),
        ),
      ),
      text: text,
    );
    await tester.touch(find.text('open'));
    return model;
  }

  Finder says(String words) => find.textContaining(joined(words));
  VoidCallback? button(WidgetTester tester, String label) => tester
      .widget<PrimaryAction>(find.widgetWithText(PrimaryAction, joined(label)))
      .onPressed;
  Future<void> type(WidgetTester tester, String figure) async {
    await tester.enterText(find.byType(TextField), figure);
    await tester.pumpAndSettle();
  }

  int balance(SpendWiseController model, [int at = 0]) =>
      model.accounts[at].balance.minorUnits;

  testWidgets(
    'shows the balance it would leave, and saves nothing until then',
    (tester) async {
      final (:ledger, :bank, wallet: _) = purse();
      final model = await open(tester, ledger, charge(ledger, bank, 2000));
      expect(says('What did this\nUSD 20 cost?'), findsOneWidget);
      expect(says('Sample Cloud, '), findsOneWidget);
      expect(find.text('98,500'), findsOneWidget);
      expect(says('app or statement shows it'), findsOneWidget);
      expect(button(tester, 'Count it'), isNull);

      final top = tester.getTopLeft(find.byType(PrimaryAction));
      await type(tester, '5600');
      expect(find.text('98,500'), findsOneWidget);
      expect(find.text('92,900'), findsOneWidget);
      expect(says('Works out at PKR 280 per USD.'), findsOneWidget);
      expect(tester.getTopLeft(find.byType(PrimaryAction)), top);
      expect(balance(model), 9850000);

      await tester.touch(says('Count PKR 5,600'));
      expect(balance(model), 9290000);
      expect(says('PKR 5,600 counted'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(balance(model), 9850000);
      expect(model.waitingEntries(), hasLength(1));
    },
  );

  testWidgets('five times off the last one asks about a zero, and lets it be', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = purse();
    final earlier = charge(ledger, bank, 1000, at: DateTime(2026, 1, 3));
    ledger.priceTransaction(earlier, const Money(minorUnits: 280000));
    final model = await open(tester, ledger, charge(ledger, bank, 2000));
    final top = tester.getTopLeft(find.byType(PrimaryAction));
    await type(tester, '560');
    expect(
      says(
        'That is PKR 28 per USD. Last time it was PKR 280. '
        'Is a zero missing?',
      ),
      findsOneWidget,
    );
    expect(tester.getTopLeft(find.byType(PrimaryAction)), top);
    await type(tester, '56000');
    expect(says('Is there a zero too many?'), findsOneWidget);
    await tester.touch(says('Count PKR 56,000'));
    expect(balance(model), 9850000 - 280000 - 5600000);
  });

  group('a balance corrected since', () {
    (LocalLedger, String) corrected() {
      final (:ledger, :bank, wallet: _) = purse();
      final id = charge(
        ledger,
        bank,
        2000,
        at: DateTime.now().subtract(const Duration(hours: 1)),
      );
      correct(ledger, bank, 9000000);
      return (ledger, id);
    }

    for (final (choice, after) in [
      ('Yes, it was already gone', 9000000),
      ('No, take it off now', 8440000),
    ]) {
      testWidgets('is asked about: $choice', (tester) async {
        final (ledger, id) = corrected();
        final model = await open(tester, ledger, id);
        expect(says('You corrected this balance'), findsOneWidget);
        expect(says('already gone from it?'), findsOneWidget);
        await type(tester, '5600');
        expect(button(tester, 'Count PKR 5,600'), isNull);
        expect(find.text('Everyday Bank stays at 90,000'), findsOneWidget);
        expect(find.text('Everyday Bank becomes 84,400'), findsOneWidget);
        await tester.touch(find.text(choice));
        await tester.touch(says('Count PKR 5,600'));
        expect(balance(model), after);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(balance(model), 9000000);
      });
    }
  });

  group('an entry for exactly that amount', () {
    (LocalLedger, String) twice([int times = 1]) {
      final (:ledger, :bank, wallet: _) = purse();
      final id = charge(ledger, bank, 2000);
      for (var i = 0; i < times; i++) {
        charge(ledger, bank, 560000, currency: 'PKR', name: 'CARD PAYMENT $i');
      }
      return (ledger, id);
    }

    testWidgets('is asked about, and joined it counts once', (tester) async {
      final (ledger, id) = twice();
      final model = await open(tester, ledger, id);
      await type(tester, '5600');
      await tester.touch(says('Count PKR 5,600'));
      expect(model.transactions, hasLength(2), reason: 'nothing saved yet');
      expect(find.text('Are these the same?'), findsOneWidget);
      expect(says('an entry for exactly PKR 5,600'), findsOneWidget);
      expect(find.text('CARD PAYMENT 0'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget, reason: 'back to it');
      await tester.touch(says('Count PKR 5,600'));

      await tester.touch(find.text('Same payment, join them'));
      expect(model.transactions, hasLength(1));
      expect(balance(model), 9290000);
      expect(find.text('Joined into one entry'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(model.transactions, hasLength(2));
      expect(balance(model), 9290000);
    });

    testWidgets('or is another payment, and both count', (tester) async {
      final (ledger, id) = twice();
      final model = await open(tester, ledger, id);
      await type(tester, '5600');
      await tester.touch(says('Count PKR 5,600'));
      await tester.touch(find.text('Two payments, count both'));
      expect(model.transactions, hasLength(2));
      expect(balance(model), 8730000);
    });

    testWidgets('and with several, which one is chosen first', (tester) async {
      final (ledger, id) = twice(3);
      final model = await open(tester, ledger, id);
      await type(tester, '5600');
      await tester.touch(says('Count PKR 5,600'));
      expect(button(tester, 'Same payment, join them'), isNull);
      await tester.touch(find.text('CARD PAYMENT 1'));
      await tester.touch(find.text('Same payment, join them'));
      expect(model.transactions, hasLength(3));
    });
  });

  testWidgets('a cost can be put right later', (tester) async {
    final (:ledger, :bank, wallet: _) = purse();
    final id = charge(ledger, bank, 2000);
    ledger.priceTransaction(id, const Money(minorUnits: 560000));
    final model = await open(tester, ledger, id);
    final field = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(field.text, '5,600');
    expect(field.selection.textInside(field.text), '5,600');
    expect(button(tester, 'Change it to PKR 5,600'), isNull);
    await type(tester, '5712');
    expect(find.text('92,900'), findsOneWidget);
    expect(find.text('92,788'), findsOneWidget);
    expect(says('Works out at PKR 285.60 per USD.'), findsOneWidget);
    await tester.touch(says('Change it to PKR 5,712'));
    expect(find.text('Cost changed'), findsOneWidget);
    expect(balance(model), 9278800);
  });

  testWidgets('money coming in is asked what it added', (tester) async {
    final (:ledger, :bank, wallet: _) = purse();
    final id = charge(ledger, bank, 2000, kind: TransactionKind.income);
    final model = await open(tester, ledger, id);
    expect(says('What did this\nUSD 20 add?'), findsOneWidget);
    expect(says('the full amount your bank added.'), findsOneWidget);
    await type(tester, '5600');
    expect(find.text('104,100'), findsOneWidget);
    await tester.touch(says('Count PKR 5,600'));
    expect(balance(model), 10410000);
  });

  testWidgets('the missing side of a move is asked by the account it reached', (
    tester,
  ) async {
    final (:ledger, :bank, :wallet) = purse(wallet: true);
    final id = charge(ledger, wallet!, 50000, to: bank);
    final model = await open(tester, ledger, id);
    expect(find.text('What arrived in\nEveryday Bank?'), findsOneWidget);
    expect(says('USD 500 left Sample Wallet on '), findsOneWidget);
    await type(tester, '137500');
    expect(find.text('236,000'), findsOneWidget);
    await tester.touch(says('Count PKR 137,500'));
    expect((balance(model), balance(model, 1)), (23600000, 190000));

    ScaffoldMessenger.of(tester.element(find.text('open')))
        .removeCurrentSnackBar();
    // The other side, and its balance named because it is not in rupees.
    await tester.pumpAndSettle();
    final context = tester.element(find.text('open'));
    askCost(context, model, entryOf(model, id), currency: 'USD');
    await tester.pumpAndSettle();
    expect(find.text('What left\nSample Wallet?'), findsOneWidget);
    await type(tester, '510');
    expect(find.text(joined('USD 1,900')), findsOneWidget);
    expect(find.text(joined('USD 1,890')), findsOneWidget);
    await tester.touch(says('Change it to USD 510'));
    expect((balance(model), balance(model, 1)), (23600000, 189000));
  });

  testWidgets('it fits at twice the text, with long amounts', (tester) async {
    final (:ledger, :bank, wallet: _) = purse();
    charge(ledger, bank, 1234567800, currency: 'PKR', name: 'CARD PAYMENT');
    final id = charge(
      ledger,
      bank,
      1234550,
      name: 'A SAMPLE COMPANY WITH A LONG NAME',
      at: DateTime.now().subtract(const Duration(hours: 1)),
    );
    correct(ledger, bank, 1234567800);
    await open(tester, ledger, id, text: 2);
    await type(tester, '12345678');
    expect(tester.takeException(), isNull);
    await tester.touch(find.text('No, take it off now'));
    await tester.touch(says('Count PKR 12,345,678'));
    expect(tester.takeException(), isNull);
    expect(find.text('Are these the same?'), findsOneWidget);
  });
}
