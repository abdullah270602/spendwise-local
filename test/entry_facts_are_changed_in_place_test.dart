import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

import 'support/money.dart';

/// Correcting an entry used to mean an edit icon and a form restating
/// everything on the screen underneath it. Each fact is its own control now:
/// touching it asks for that one thing, keeps it at once, and can be undone.
///
/// Run against a real ledger, because what matters is what was written, and
/// what was left alone.
///
/// Every name and figure below is invented.
void main() {
  late LocalLedger ledger;
  late SpendWiseController model;
  late String bank, pot, entryId;

  setUp(() {
    ledger = LocalLedger.openInMemoryForTests();
    bank = ledger.addAccount(
      name: 'Everyday',
      type: domain.AccountType.bank,
      openingBalanceMinor: 10000000,
    );
    pot = ledger.addAccount(
      name: 'Rainy day',
      type: domain.AccountType.savings,
      openingBalanceMinor: 2000000,
    );
  });

  tearDown(() {
    model.dispose();
    ledger.close();
  });

  TransactionViewData now() =>
      model.transactions.firstWhere((item) => item.id == entryId);

  Future<void> open(
    WidgetTester tester, {
    domain.TransactionKind kind = domain.TransactionKind.expense,
    String currency = 'PKR',
    String title = 'Corner Grocer',
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final transfer = kind == domain.TransactionKind.transfer;
    entryId = ledger.addManualTransaction(
      kind: kind,
      amountMinor: 1500000,
      currency: currency,
      occurredAt: DateTime(2026, 9, 3, 10),
      accountId: transfer ? null : bank,
      fromAccountId: transfer ? bank : null,
      toAccountId: transfer ? pot : null,
      description: title,
      categoryId: transfer
          ? 'transfer'
          : kind == domain.TransactionKind.income
          ? 'income'
          : 'groceries',
    );
    model = SpendWiseController.forTests(ledger);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: TransactionDetailsScreen(viewModel: model, transaction: now()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder.first);
    await tester.pumpAndSettle();
    await tester.tap(finder.first);
    await tester.pumpAndSettle();
  }

  Future<void> undo(WidgetTester tester) => tap(tester, find.text('Undo'));

  testWidgets('the name', (tester) async {
    await open(tester);
    await tap(tester, find.text('Corner Grocer'));
    await tester.enterText(find.byType(TextField), 'Lane Grocer');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Rename'));

    expect(now().title, 'Lane Grocer');
    expect(now().amount.minorUnits, -1500000);
    expect(now().category, 'Groceries');
    expect(now().accountId, bank);
    expect(find.text('Lane Grocer'), findsOneWidget);

    await undo(tester);
    expect(now().title, 'Corner Grocer');
  });

  testWidgets('the amount, and the balance under the account follows', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.text(joined('−PKR 15,000')));
    await tester.enterText(find.byType(TextField), '0');
    await tap(tester, find.text('Change the amount'));
    expect(find.text('Enter an amount above zero.'), findsOneWidget);
    expect(now().amount.minorUnits, -1500000, reason: 'nothing was kept');

    await tester.enterText(find.byType(TextField), '12,000');
    await tap(tester, find.text('Change the amount'));

    expect(now().amount.minorUnits, -1200000);
    expect(find.text('88,000'), findsOneWidget);

    await undo(tester);
    expect(now().amount.minorUnits, -1500000);
    expect(find.text('85,000'), findsOneWidget);
  });

  group('the date', () {
    /// Answers the two pickers: a day of the month being shown, or of the one
    /// before, and then a time.
    Future<void> pick(
      WidgetTester tester,
      String day, {
      bool back = false,
    }) async {
      if (back) await tap(tester, find.byTooltip('Previous month'));
      await tap(tester, find.text(day));
      await tap(tester, find.text('OK'));
      await tap(tester, find.text('OK'));
    }

    int balanceAfter(String id) => model.transactions
        .firstWhere((item) => item.id == id)
        .balances
        .single
        .afterMinor;

    testWidgets('moves to another month, and the balances around it follow', (
      tester,
    ) async {
      // Between the two dates the entry will have had.
      final between = ledger.addManualTransaction(
        kind: domain.TransactionKind.expense,
        amountMinor: 100000,
        occurredAt: DateTime(2026, 8, 20, 9),
        accountId: bank,
        description: 'Lane Grocer',
        categoryId: 'groceries',
      );
      await open(tester);
      expect(balanceAfter(between), 9900000);
      expect(balanceAfter(entryId), 8400000);

      await tap(tester, find.text(whenWords(DateTime(2026, 9, 3, 10))));
      await pick(tester, '15', back: true);
      expect(now().occurredAt, DateTime(2026, 8, 15, 10));
      expect(
        find.text('Now on ${whenWords(DateTime(2026, 8, 15, 10))}.'),
        findsOneWidget,
      );
      expect(now().amount.minorUnits, -1500000);
      expect((now().accountId, now().category), (bank, 'Groceries'));
      expect(balanceAfter(entryId), 8500000);
      expect(balanceAfter(between), 8400000);
      int spent(int month) =>
          ledger.spendingByCategory(
            month: DateTime(2026, month),
          )['Groceries'] ??
          0;
      expect((spent(8), spent(9)), (1600000, 0));
      expect(
        model.accounts.firstWhere((item) => item.id == bank).balance.minorUnits,
        8400000,
        reason: 'what the account holds does not turn on when it was spent',
      );

      await undo(tester);
      expect(now().occurredAt, DateTime(2026, 9, 3, 10));
      expect(balanceAfter(between), 9900000);
      expect((spent(8), spent(9)), (100000, 1500000));
    });

    testWidgets('left as it was when either picker is left', (tester) async {
      await open(tester);
      final date = find.text(whenWords(DateTime(2026, 9, 3, 10)));
      await tap(tester, date);
      await tap(tester, find.text('Cancel'));
      expect(now().occurredAt, DateTime(2026, 9, 3, 10));
      await tap(tester, date);
      await tap(tester, find.text('15'));
      await tap(tester, find.text('OK'));
      await tap(tester, find.text('Cancel'));
      expect(now().occurredAt, DateTime(2026, 9, 3, 10));
      // Saying yes to what it already was is no change.
      await tap(tester, date);
      await pick(tester, '3');
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('takes the loan it opened with it', (tester) async {
      await open(tester);
      await model.openDebt(
        transactionId: entryId,
        kind: DebtKind.lent,
        counterparty: 'Sample Friend',
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text(whenWords(DateTime(2026, 9, 3, 10))));
      await pick(tester, '2');
      expect(model.debts.single.openedAt, DateTime(2026, 9, 2, 10));
      expect(now().debtId, isNotNull);
    });

    testWidgets('is plain where a bank gave it', (tester) async {
      await open(tester);
      final entry = TransactionViewData(
        id: 'captured',
        title: 'Corner Grocer',
        subtitle: '',
        amount: const MoneyViewData(-1000),
        kind: TransactionKind.expense,
        occurredAt: DateTime(2026, 9, 3, 11),
        category: 'Groceries',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: TransactionDetailsScreen(
            key: UniqueKey(),
            viewModel: model,
            transaction: entry,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(whenWords(entry.occurredAt)));
      await tester.pumpAndSettle();
      expect(find.text('OK'), findsNothing);
    });
  });

  testWidgets('the account', (tester) async {
    await open(tester);
    await tap(tester, find.text('Everyday'));
    await tap(tester, find.text('Rainy day'));

    expect(now().accountId, pot);
    expect(find.text('Rainy day'), findsOneWidget);
    await undo(tester);
    expect(now().accountId, bank);
  });

  testWidgets('an expense that was a transfer asks only where it went', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.text('Expense'));
    await tap(tester, find.text('Transfer'));
    expect(find.text('Where did it go?'), findsOneWidget);
    expect(
      now().kind,
      TransactionKind.expense,
      reason: 'half an answer is not kept',
    );
    await tap(tester, find.text('Rainy day'));

    expect(now().kind, TransactionKind.transfer);
    expect((now().accountId, now().toAccountId), (bank, pot));
    expect(
      now().category,
      'Between your accounts',
      reason: 'a transfer left under Groceries would teach the wrong thing',
    );

    await undo(tester);
    expect(now().kind, TransactionKind.expense);
    expect(now().accountId, bank);
    expect(now().category, 'Groceries');
  });

  testWidgets('and income that was a transfer arrived where it was filed', (
    tester,
  ) async {
    await open(tester, kind: domain.TransactionKind.income);
    await tap(tester, find.text('Income'));
    await tap(tester, find.text('Transfer'));
    expect(find.text('Where did it come from?'), findsOneWidget);
    await tap(tester, find.text('Rainy day'));

    expect((now().accountId, now().toAccountId), (pot, bank));
  });

  testWidgets('choosing the other end of a transfer turns it round', (
    tester,
  ) async {
    await open(tester, kind: domain.TransactionKind.transfer);
    await tap(tester, find.text('Everyday'));
    await tap(tester, find.text('Rainy day').last);

    expect((now().accountId, now().toAccountId), (pot, bank));
    await undo(tester);
    expect((now().accountId, now().toAccountId), (bank, pot));
  });

  testWidgets('the category, and whether the next one follows it', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(Switch), findsNothing, reason: 'nobody has asked');
    await tap(tester, find.text('Groceries'));
    await tap(tester, find.text('Transport'));

    expect(now().category, 'Transport');
    expect(
      model.filesItself('Corner Grocer'),
      isFalse,
      reason: 'one payment was filed, and only that was said',
    );

    await tap(tester, find.byType(Switch));
    expect(model.filesItself('Corner Grocer'), isTrue);
    expect(
      find.text('Corner Grocer now files itself under Transport.'),
      findsOneWidget,
    );

    await tap(tester, find.byType(Switch));
    expect(model.filesItself('Corner Grocer'), isFalse);
    expect(
      now().category,
      'Transport',
      reason: 'the rule went, not the filing',
    );
  });

  testWidgets('fixing another fact leaves a standing rule standing', (
    tester,
  ) async {
    // The ledger takes "do not remember" to mean "forget", so a correction
    // that said nothing about the category would have retired the rule.
    await open(tester);
    await tap(tester, find.text('Groceries'));
    await tap(tester, find.text('Groceries').last);
    await tap(tester, find.byType(Switch));
    expect(model.filesItself('Corner Grocer'), isTrue);

    await tap(tester, find.text('Everyday'));
    await tap(tester, find.text('Rainy day'));
    expect(model.filesItself('Corner Grocer'), isTrue);
    expect(find.text('Moved to Rainy day.'), findsOneWidget);
    await undo(tester);
    expect(model.filesItself('Corner Grocer'), isTrue);
  });

  testWidgets('what a foreign charge cost is asked in the account\'s money', (
    tester,
  ) async {
    await open(tester, currency: 'USD');
    expect(find.textContaining('Not counted yet.'), findsOneWidget);
    expect(find.text('Balance'), findsNothing, reason: 'it moved none');
    await tap(tester, find.text('Add cost'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
      reason: 'the dollar figure offered as rupees is a wrong answer',
    );
    await tester.enterText(find.byType(TextField), '42,000');
    await tester.pumpAndSettle();
    await tap(tester, find.text(joined('Count PKR 42,000')));

    expect(now().amount.currency, 'PKR');
    expect(now().amount.minorUnits, -4200000);
    expect(find.textContaining('Not counted yet.'), findsNothing);

    // Both figures stay, and each is the way to put itself right.
    expect(find.text(joined('−PKR 42,000')), findsOneWidget);
    await tap(tester, find.text(joined('USD 15,000')));
    await tester.enterText(find.byType(TextField), '150');
    await tap(tester, find.text('Change the amount'));
    expect(now().amount.minorUnits, -4200000);
    expect(now().other!.minorUnits, 15000);
    await undo(tester);
    expect(now().amount.minorUnits, -4200000);
    expect(now().other!.minorUnits, 1500000);
  });

  for (final kind in domain.TransactionKind.values) {
    testWidgets('$kind and its sheets fit at 360dp and twice the text', (
      tester,
    ) async {
      await open(
        tester,
        kind: kind,
        title: 'Shahrah Motorway Service Plaza and Filling Station',
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      for (final (touch, close) in [
        ('Shahrah Motorway Service Plaza and Filling Station', 'Rename'),
        (
          switch (kind) {
            domain.TransactionKind.expense => 'Expense',
            domain.TransactionKind.income => 'Income',
            domain.TransactionKind.transfer => 'Transfer',
          },
          'What was this?',
        ),
        ('Everyday', 'Rainy day'),
      ]) {
        await tap(tester, find.text(touch));
        expect(find.text(close), findsWidgets);
        expect(tester.takeException(), isNull, reason: touch);
        await tester.tapAt(const Offset(180, 10));
        await tester.pumpAndSettle();
      }
      await tap(tester, find.text('Where this came from'));
      if (kind != domain.TransactionKind.transfer) {
        await tap(tester, find.text('Whose money was this?'));
        await tap(tester, find.text("I'm holding it for someone"));
        expect(tester.takeException(), isNull);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
