import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/money_words.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:spendwise/features/debts/debt_sheets.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart'
    show DebtKind;
import 'package:spendwise/features/transactions/cost_sheet.dart';
import 'package:spendwise/features/transactions/manual_transaction_sheet.dart';

import 'support/foreign.dart';
import 'support/money.dart';

/// Writing an entry by hand where accounts are kept in two currencies, and
/// loans in one that is not the home one.
void main() {
  setUpAll(loadLetters);

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger, {
    double text = 1,
  }) async {
    final model = await pumpScreen(
      tester,
      ledger,
      (model) => Builder(
        builder: (context) => TextButton(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (_) => ManualTransactionSheet(viewModel: model),
          ),
          child: const Text('open'),
        ),
      ),
      text: text,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return model;
  }

  Finder field(String hint) => find.byWidgetPredicate(
    (it) => it is TextField && it.decoration?.hintText == hint,
  );

  Future<void> move(WidgetTester tester, {String? arrived}) async {
    await tester.enterText(field('0'), '28000');
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();
    await tester.touch(find.text('Choose'));
    await tester.tap(find.text('Sample Wallet'));
    await tester.pumpAndSettle();
    expect(find.text('Arrived in USD'), findsOneWidget);
    if (arrived != null) {
      await tester.enterText(field('If known'), arrived);
    }
    await tester.enterText(field('Everyday Bank to Sample Wallet'), 'Top-up');
    await tester.pumpAndSettle();
    await tester.touch(find.text('Add transfer'));
  }

  int balance(SpendWiseController model, String name) =>
      model.accounts.firstWhere((it) => it.name == name).balance.minorUnits;

  testWidgets('it takes the currency of its account', (tester) async {
    final (:ledger, bank: _, wallet: _) = purse(wallet: true);
    final model = await open(tester, ledger);
    TextField amount() => tester.widget(field('0'));
    expect(amount().decoration!.prefixText, 'PKR  ');
    await tester.touch(find.text('Everyday Bank'));
    await tester.tap(find.text('Sample Wallet'));
    await tester.pumpAndSettle();
    expect(amount().decoration!.prefixText, 'USD  ');
    await tester.enterText(field('0'), '12.50');
    await tester.enterText(field('Who or what for'), 'Sample Cloud');
    await tester.touch(find.text('Add expense'));
    final entry = model.transactions.single;
    expect(formatMoney(model.moneyOf(entry).lead), joined('−USD 12.50'));
    expect(balance(model, 'Sample Wallet'), 238750);
  });

  testWidgets('what arrived is written down with what left', (tester) async {
    final (:ledger, bank: _, wallet: _) = purse(wallet: true);
    final model = await open(tester, ledger);
    await move(tester, arrived: '100');
    expect(find.byType(ManualTransactionSheet), findsNothing);
    expect(model.waitingEntries(), isEmpty);
    expect(balance(model, 'Everyday Bank'), 7050000);
    expect(balance(model, 'Sample Wallet'), 250000);
  });

  testWidgets('not knowing it leaves it waiting', (tester) async {
    final (:ledger, bank: _, wallet: _) = purse(wallet: true);
    final model = await open(tester, ledger);
    await move(tester);
    expect(find.byType(ManualTransactionSheet), findsNothing);
    expect(model.waitingEntries().single.between, isNotNull);
    expect(balance(model, 'Sample Wallet'), 240000);
  });

  testWidgets('money that may be in already is asked about first', (
    tester,
  ) async {
    final (:ledger, bank: _, :wallet) = purse(wallet: true);
    charge(ledger, wallet!, 10000, kind: TransactionKind.income);
    final model = await open(tester, ledger);
    await move(tester, arrived: '100');
    expect(find.byType(CostSheet), findsOneWidget);
    await tester.touch(find.textContaining(joined('Count USD 100')));
    expect(find.text('Are these the same?'), findsOneWidget);
    expect(balance(model, 'Sample Wallet'), 250000, reason: 'not yet twice');
  });

  testWidgets('it fits at any size of text', (tester) async {
    for (final text in [1.0, 1.3, 2.0]) {
      final (:ledger, bank: _, wallet: _) = purse(wallet: true);
      await open(tester, ledger, text: text);
      await tester.enterText(field('0'), '1234567890.50');
      await tester.tap(find.text('Transfer'));
      await tester.pumpAndSettle();
      await tester.touch(find.text('Choose'));
      await tester.touch(find.text('Sample Wallet'));
      await tester.enterText(field('If known'), '1234567890.50');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'at $text');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('money lent is asked about as soon as it is written down', (
    tester,
  ) async {
    final (:ledger, bank: _, wallet: _) = purse();
    await open(tester, ledger);
    await tester.enterText(field('0'), '500');
    await tester.enterText(field('Who or what for'), 'Sample Friend');
    await tester.touch(find.textContaining('or say it was lent'));
    await tester.touch(find.text('This is money lent, borrowed or held'));
    await tester.touch(find.text('Add expense'));
    expect(find.text('Whose money was it?'), findsOneWidget);
  });

  testWidgets('a loan in dollars says so on every line of it', (tester) async {
    final (:ledger, bank: _, :wallet) = purse(wallet: true);
    final id = charge(ledger, wallet!, 50000, name: 'Sample Friend');
    final debt = ledger.openDebt(
      transactionId: id,
      kind: DebtKind.lent,
      counterparty: 'Sample Friend',
    );
    ledger.settleDebt(debtId: debt.id, amountMinor: 12000);
    for (final text in [1.0, 2.0]) {
      final model = await pumpScreen(
        tester,
        ledger,
        (model) => Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                openDebt(context, viewModel: model, debt: model.debts.single),
            child: const Text('open'),
          ),
        ),
        text: text,
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(joined('USD 380')), findsOneWidget);
      expect(find.text(joined('USD 120 of USD 500 back')), findsOneWidget);
      await tester.touch(find.text('Write it off'));
      expect(find.text(joined('Write off USD 380')), findsOneWidget);
      expect(model.debts, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    }
  });
}
