import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/period_figures.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/domain/domain.dart' show AccountType;
import 'package:spendwise/features/debts/debt_sheets.dart' as sheets;
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

import 'support/foreign.dart';

void main() {
  setUpAll(loadLetters);
  late LocalLedger ledger;
  late String bank;
  setUp(() {
    ledger = LocalLedger.openInMemoryForTests();
    bank = ledger.addAccount(
      name: 'Everyday',
      type: AccountType.bank,
      openingBalanceMinor: 50000000,
    );
    ledger.completeOnboarding();
  });
  tearDown(() => ledger.close());

  String add(
    domain.TransactionKind kind,
    int major,
    DateTime at, {
    String name = 'Committee',
    String? on,
  }) => ledger.addManualTransaction(
    kind: kind,
    amountMinor: major * 100,
    occurredAt: at,
    accountId: on ?? bank,
    description: name,
  );
  String out(int major, [int month = 1]) => add(
    domain.TransactionKind.expense,
    major,
    DateTime.utc(2026, month, 5, 9),
  );
  String into(int major, [int month = 1]) => add(
    domain.TransactionKind.income,
    major,
    DateTime.utc(2026, month, 5, 10),
  );
  String lend(String entry, [String name = 'Committee']) => ledger
      .openDebt(transactionId: entry, kind: DebtKind.lent, counterparty: name)
      .id;

  /// What is between the two, in whole rupees: positive is owed to the owner.
  int net(String debt) {
    final it = ledger.debt(debt)!;
    return (it.lent ? it.outstandingMinor : -it.outstandingMinor) ~/ 100;
  }

  void join(String debt, String entry) =>
      ledger.joinDebt(debtId: debt, transactionId: entry);

  test('a whole committee, and neither spending nor income sees it', () {
    out(700); // something really bought
    into(9000); // something really earned
    ({int spent, int income, int available, int lent, int owed}) figures() {
      final model = SpendWiseController.forTests(ledger);
      final balance = model.balanceIn('PKR');
      final all = periodFigures(
        transactions: model.transactions,
        from: DateTime(2026),
        to: DateTime(2027),
        currency: 'PKR',
      );
      return (
        spent: all.spent ~/ 100,
        // What is left of "came in" once loan money is set aside.
        income: (all.received - all.loanIn) ~/ 100,
        available: balance.available ~/ 100,
        lent: balance.lent ~/ 100,
        owed: balance.owed ~/ 100,
      );
    }

    void expectUntouched() {
      expect(figures().spent, 700);
      expect(figures().income, 9000);
    }

    final debt = lend(out(10000));
    expectUntouched();
    for (var month = 2; month <= 4; month++) {
      join(debt, out(10000, month));
      expect(net(debt), month * 10000);
      expectUntouched();
    }
    expect(figures().lent, 40000);
    expect(figures().available, 500000 - 700 + 9000 - 40000);

    // Month four: all of it arrives.
    join(debt, into(100000, 4));
    expect(net(debt), -60000);
    expect(ledger.debt(debt)!.kind, DebtKind.borrowed);
    expect(figures().lent, 0);
    expect(figures().owed, 60000);
    // Borrowed money is there to be spent, unlike held money.
    expect(figures().available, 500000 - 700 + 9000 - 40000 + 100000);
    expectUntouched();

    for (var month = 5; month <= 10; month++) {
      expect(ledger.debt(debt)!.isSettled, isFalse);
      join(debt, out(10000, month));
      expect(net(debt), -60000 + (month - 4) * 10000);
      expectUntouched();
    }
    final done = ledger.debt(debt)!;
    expect(done.isSettled, isTrue);
    expect(done.outstandingMinor, 0);
    expect(done.closedAt!.month, 10);
    expect(ledger.debts(includeSettled: false), isEmpty);
    expect(figures().lent, 0);
    expect(figures().owed, 0);
    expect(figures().available, 500000 - 700 + 9000);
  });

  test('a loan nobody joined anything to is what it always was', () {
    final debt = lend(out(5000));
    ledger.settleDebt(debtId: debt, amountMinor: 200000);
    final before = ledger.debt(debt)!;
    expect(before.isTotal, isFalse);
    expect(before.settledByHandMinor, 200000);
    lend(out(400, 2), 'Someone');
    final after = ledger.debt(debt)!;
    expect(
      (after.principalMinor, after.settledMinor, after.settledByHandMinor),
      (500000, 200000, 200000),
    );
    expect(
      ledger.everyRowForTests()['debt_settlements']!.map(
        (it) => it['went_out'],
      ),
      [null],
    );
  });

  test('deleting an entry takes it out, and undo puts it back', () {
    final first = out(10000);
    final debt = lend(first);
    final second = into(10000, 2);
    join(debt, second);
    expect(ledger.debt(debt)!.isSettled, isTrue);

    ledger.deleteTransaction(second);
    expect(net(debt), 10000);
    expect(ledger.debt(debt)!.isSettled, isFalse, reason: 'open by itself');
    ledger.restoreTransaction(second);
    expect(ledger.debt(debt)!.isSettled, isTrue);

    ledger.deleteTransaction(first);
    expect(net(debt), -10000);
    ledger.restoreTransaction(first);
    expect(net(debt), 0);
  });

  test('an entry whose amount is corrected moves the total with it', () {
    final debt = lend(out(10000));
    final second = out(5000, 2);
    join(debt, second);
    final item = ledger.snapshot().transactions.firstWhere(
      (it) => it.id == second,
    );
    ledger.updateTransaction(
      id: second,
      kind: item.kind,
      amountMinor: 700000,
      occurredAt: item.occurredAt,
      accountId: bank,
      description: item.description!,
    );
    expect(net(debt), 17000);
  });

  test('taken out it is ordinary again, and can go back', () {
    final debt = lend(out(10000));
    final second = out(5000, 2);
    join(debt, second);
    ledger.leaveDebt(second);
    expect(net(debt), 10000);
    final item = ledger.snapshot().transactions.firstWhere(
      (it) => it.id == second,
    );
    expect(item.debtId, isNull);
    expect(item.locked, isTrue);
    join(debt, second);
    expect(net(debt), 15000);
    expect(ledger.everyRowForTests()['debt_settlements'], hasLength(1));
  });

  test('the first entry can be taken out too, and put back', () {
    final first = out(10000);
    final debt = lend(first);
    join(debt, out(5000, 2));
    ledger.leaveDebt(first);
    expect(net(debt), 5000);
    join(debt, first);
    expect(net(debt), 15000);
  });

  test('an entry that turned round while it was out counts its new way', () {
    void turn(String id) {
      final item = ledger.snapshot().transactions.firstWhere(
        (it) => it.id == id,
      );
      ledger.updateTransaction(
        id: id,
        kind: domain.TransactionKind.income,
        amountMinor: item.amount.minorUnits,
        occurredAt: item.occurredAt,
        accountId: bank,
        description: item.description!,
      );
    }

    final first = out(10000);
    final debt = lend(first);
    ledger.settleDebt(debtId: debt, amountMinor: 100000);
    final second = out(5000, 2);
    join(debt, second);
    expect(net(debt), 14000);

    ledger.leaveDebt(second);
    turn(second);
    join(debt, second);
    expect(net(debt), 4000);

    ledger.leaveDebt(first);
    turn(first);
    join(debt, first);
    expect(net(debt), -16000);
  });

  test('part of an entry stays a part, when loans are joined', () {
    final a = lend(out(10000), 'Sana');
    ledger.settleDebt(
      debtId: a,
      amountMinor: 300000,
      transactionId: into(5000, 2),
    );
    final b = lend(out(2000, 3), 'Sana A');
    expect((net(a), net(b)), (7000, 2000));
    ledger.mergeDebts(from: a, into: b);
    expect(net(b), 9000);
    ledger.settleDebt(
      debtId: b,
      amountMinor: 100000,
      transactionId: into(5000, 4),
    );
    expect(net(b), 8000);
  });

  test('an entry in one loan cannot be put in another', () {
    final debt = lend(out(10000));
    final other = out(100);
    lend(other, 'Someone');
    expect(() => join(debt, other), throwsFormatException);
    expect(net(debt), 10000);
  });

  test('a repayment recorded in the usual way joins a total', () {
    final debt = lend(out(10000));
    join(debt, out(5000, 2));
    final back = into(20000, 3);
    ledger.settleDebt(debtId: debt, amountMinor: 2000000, transactionId: back);
    expect(net(debt), -5000);
    // Cash by hand always goes towards nothing.
    ledger.settleDebt(debtId: debt, amountMinor: 200000);
    expect(net(debt), -3000);
    expect(ledger.debt(debt)!.handNetMinor, 200000);
  });

  test('a total written off stays so until something joins it', () {
    final debt = lend(out(10000));
    join(debt, out(5000, 2));
    ledger.closeDebt(debt);
    expect(ledger.debt(debt)!.isSettled, isTrue);
    expect(ledger.debt(debt)!.outstandingMinor, 1500000);
    join(debt, into(4000, 3));
    expect(ledger.debt(debt)!.isSettled, isFalse);
  });

  test('dropping it leaves the money where it was', () {
    final debt = lend(out(10000));
    join(debt, into(3000, 2));
    final before = ledger.snapshot().accountBalanceMinor(bank);
    ledger.removeDebt(debt);
    expect(ledger.snapshot().accountBalanceMinor(bank), before);
    expect(
      ledger.snapshot().transactions.every((it) => it.debtId == null),
      isTrue,
    );
    expect(ledger.everyRowForTests()['debt_settlements'], isEmpty);
  });

  test('joining does not move a figure an older deletion had settled', () {
    // An ordinary loan goes on counting an entry deleted since.
    final debt = lend(out(10000));
    final back = into(4000, 2);
    ledger
      ..settleDebt(debtId: debt, amountMinor: 400000, transactionId: back)
      ..deleteTransaction(back);
    expect(net(debt), 6000);
    join(debt, out(1000, 3));
    expect(net(debt), 7000);
    expect(ledger.debt(debt)!.handNetMinor, -400000);
  });

  group('two loans made one', () {
    test('come to what they came to, with every entry in one place', () {
      final a = lend(out(10000), 'Sana');
      ledger.settleDebt(debtId: a, amountMinor: 100000);
      final owed = into(4000, 2);
      final b = ledger
          .openDebt(
            transactionId: owed,
            kind: DebtKind.borrowed,
            counterparty: 'Sana A',
            note: 'For the deposit',
          )
          .id;
      final paid = out(500, 3);
      ledger.settleDebt(debtId: b, amountMinor: 50000, transactionId: paid);
      expect((net(a), net(b)), (9000, -3500));

      ledger.mergeDebts(from: b, into: a);
      expect(net(a), 5500);
      expect(ledger.debt(b), isNull);
      expect(ledger.debt(a)!.counterparty, 'Sana');
      expect(ledger.debt(a)!.note, 'For the deposit');
      final entries = {
        for (final it in ledger.snapshot().transactions) it.id: it.debtId,
      };
      expect((entries[owed], entries[paid]), (a, a));
      ledger.deleteTransaction(owed);
      expect(net(a), 9500);
    });

    test('and never across currencies, nor with held money', () {
      final a = lend(out(10000));
      final dollars = ledger.addAccount(
        name: 'Dollars',
        type: AccountType.bank,
        currency: 'USD',
      );
      final abroad = add(
        domain.TransactionKind.expense,
        50,
        DateTime.utc(2026, 2),
        on: dollars,
      );
      final b = lend(abroad, 'Sana');
      final held = ledger
          .openDebt(
            transactionId: into(300),
            kind: DebtKind.holding,
            counterparty: 'Sana',
          )
          .id;
      final rows = '${ledger.everyRowForTests()}';
      expect(() => ledger.mergeDebts(from: b, into: a), throwsFormatException);
      expect(
        () => ledger.mergeDebts(from: held, into: a),
        throwsFormatException,
      );
      expect(() => join(held, out(100, 3)), throwsFormatException);
      ledger.deleteTransaction(
        ledger
            .snapshot()
            .transactions
            .firstWhere((it) => it.amount.minorUnits == 10000)
            .id,
      );
      final another = add(
        domain.TransactionKind.expense,
        20,
        DateTime.utc(2026, 3),
        on: dollars,
      );
      expect(() => join(a, another), throwsFormatException);
      expect(net(a), 10000);
      expect(rows, contains('Sana'));
      expect(
        ledger.everyRowForTests()['debt_settlements'],
        isEmpty,
        reason: 'a refusal leaves nothing half done',
      );
    });
  });

  test('its kind cannot be changed, because it has two', () {
    final debt = lend(out(10000));
    join(debt, out(5000, 2));
    expect(
      () => ledger.changeDebtKind(debt, DebtKind.holding),
      throwsFormatException,
    );
  });

  test('a total comes through the migrations again as it was', () {
    final debt = lend(out(10000));
    join(debt, into(100000, 2));
    ledger.rerunMigrationsForTests();
    expect(net(debt), -90000);
  });

  group('on screen', () {
    Future<SpendWiseController> open(
      WidgetTester tester,
      Widget Function(SpendWiseController) build, {
      double text = 1,
    }) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final model = SpendWiseController.forTests(ledger);
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: Scaffold(body: build(model)),
        ),
      );
      await tester.pumpAndSettle();
      return model;
    }

    Future<void> tapOn(WidgetTester tester, String label) async {
      await tester.ensureVisible(find.text(label).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    for (final text in [1.0, 2.0]) {
      testWidgets('an open name is offered, and says what it comes to, '
          'at $text', (tester) async {
        final debt = lend(out(40000), 'Office committee');
        ledger.openDebt(
          transactionId: into(300),
          kind: DebtKind.holding,
          counterparty: 'Held for Bilal',
        );
        final prize = into(100000, 4);
        await open(
          tester,
          (model) => Builder(
            builder: (context) => TextButton(
              onPressed: () => sheets.markAsLoan(
                context,
                viewModel: model,
                transaction: model.transactions.firstWhere(
                  (it) => it.id == prize,
                ),
                kind: DebtKind.borrowed,
              ),
              child: const Text('mark'),
            ),
          ),
          text: text,
        );
        await tester.tap(find.text('mark'));
        await tester.pumpAndSettle();
        expect(find.text('Held for Bilal'), findsNothing);
        expect(find.text('Record what you owe'), findsOneWidget);
        await tapOn(tester, 'Office committee');
        expect(
          find.text('You will owe Office committee 60,000.'),
          findsOneWidget,
        );
        expect(find.text('Note, if it helps'), findsNothing);
        await tapOn(tester, 'Add it to the total');
        expect(net(debt), -60000);
        expect(ledger.debts(), hasLength(2));
        expect(tester.takeException(), isNull);
      });

      testWidgets('its entry shows both ways, and can be taken out, at $text', (
        tester,
      ) async {
        final debt = lend(out(40000), 'Office committee');
        final prize = into(100000, 4);
        join(debt, prize);
        await open(
          tester,
          (model) => TransactionDetailsScreen(
            viewModel: model,
            transaction: model.transactions.firstWhere((it) => it.id == prize),
          ),
          text: text,
        );
        await tester.scrollUntilVisible(
          find.text('Take this entry out'),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Not counted as income.'), findsOneWidget);
        await tapOn(tester, 'Take this entry out');
        expect(net(debt), 40000);
        await tapOn(tester, 'Undo');
        expect(net(debt), -60000);
        expect(tester.takeException(), isNull);
      });

      testWidgets('two loans are joined from either, at $text', (tester) async {
        lend(out(5000), 'Sana');
        final second = lend(out(2000, 2), 'Sana A');
        await open(
          tester,
          (model) => Builder(
            builder: (context) => TextButton(
              onPressed: () => sheets.openDebt(
                context,
                viewModel: model,
                debt: model.debts.firstWhere((it) => it.id == second),
              ),
              child: const Text('open'),
            ),
          ),
          text: text,
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('Kind'), findsOneWidget);
        await tapOn(tester, 'Join with another');
        await tapOn(tester, 'Sana');
        expect(find.text('Sana A will owe you 7,000.'), findsOneWidget);
        await tapOn(tester, 'Join them');
        expect(ledger.debts(), hasLength(1));
        expect(net(second), 7000);
        expect(find.text('Kind'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
