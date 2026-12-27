import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:spendwise/features/accounts/account_screen.dart';
import 'package:spendwise/features/transactions/cost_sheet.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';
import 'package:spendwise/widgets/waiting_line.dart';

import 'support/foreign.dart';
import 'support/money.dart';

/// The page of one account: every figure on it is what that account moved by.
void main() {
  setUpAll(loadLetters);
  setUp(() => ledgerWaitingRequest.value = null);

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger,
    String name, {
    double text = 1,
  }) => pumpScreen(
    tester,
    ledger,
    (model) => AccountScreen(
      viewModel: model,
      account: model.accounts.firstWhere((it) => it.name == name),
    ),
    text: text,
    height: 2000,
  );

  LocalLedger both() {
    final (:ledger, :bank, :wallet) = purse(wallet: true);
    final now = DateTime.now();
    charge(ledger, wallet!, 1500, name: 'Sample Cloud', at: now);
    final id = charge(
      ledger,
      bank,
      2800000,
      currency: 'PKR',
      to: wallet,
      at: now,
    );
    ledger.priceTransaction(
      id,
      const Money(minorUnits: 10000, currency: 'USD'),
    );
    return ledger;
  }

  testWidgets('the one in dollars', (tester) async {
    await open(tester, both(), 'Sample Wallet');
    expect(find.text(joined('−USD 15')), findsOneWidget);
    expect(find.text(joined('+USD 100')), findsOneWidget);
    expect(find.text(joined('PKR 28,000')), findsOneWidget);
    expect(find.text(joined('USD 100')), findsOneWidget, reason: 'came in');
    expect(find.text(joined('USD 15')), findsOneWidget, reason: 'went out');
  });

  testWidgets('and the one it came from', (tester) async {
    await open(tester, both(), 'Everyday Bank');
    expect(find.text('−28,000'), findsOneWidget);
    expect(find.text(joined('→ USD 100')), findsOneWidget);
    expect(find.text('28,000'), findsOneWidget, reason: 'went out');
  });

  testWidgets('with only one way moved, only that one is drawn', (
    tester,
  ) async {
    final (:ledger, bank: _, :wallet) = purse(wallet: true);
    charge(ledger, wallet!, 1500, at: DateTime.now());
    await open(tester, ledger, 'Sample Wallet');
    expect(find.textContaining('Out, '), findsOneWidget);
    expect(find.textContaining('In, '), findsNothing);
  });

  testWidgets('one waiting is asked about there, several are shown together', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = purse();
    charge(ledger, bank, 2000);
    await open(tester, ledger, 'Everyday Bank');
    await tester.tap(find.byType(WaitingLine));
    await tester.pumpAndSettle();
    expect(find.byType(CostSheet), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    charge(ledger, bank, 900);
    await open(tester, ledger, 'Everyday Bank');
    await tester.tap(find.byType(WaitingLine));
    await tester.pumpAndSettle();
    expect(find.byType(CostSheet), findsNothing);
    expect(ledgerWaitingRequest.value, (accountId: bank));
  });

  testWidgets('it fits at any size of text, with long amounts', (tester) async {
    for (final text in [1.0, 1.3, 2.0]) {
      final (:ledger, :bank, :wallet) = purse(wallet: true);
      final now = DateTime.now();
      charge(ledger, wallet!, 1234567850, at: now);
      charge(ledger, wallet, 1234567850, kind: TransactionKind.income, at: now);
      charge(ledger, bank, 1234567850, at: now);
      charge(ledger, bank, 1234567850, to: wallet, at: now);
      for (final name in ['Everyday Bank', 'Sample Wallet']) {
        await open(tester, ledger, name, text: text);
        expect(tester.takeException(), isNull, reason: '$name at $text');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
