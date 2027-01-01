import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/debts/debt_sheets.dart' as sheets;
import 'package:spendwise/features/debts/loan_story.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'support/foreign.dart';

void main() {
  setUpAll(loadLetters);
  late LocalLedger ledger;
  late String bank;
  setUp(() {
    ledger = LocalLedger.openInMemoryForTests();
    bank = ledger.addAccount(
      name: 'Everyday 4417',
      type: domain.AccountType.bank,
      openingBalanceMinor: 50000000,
    );
    ledger.completeOnboarding();
  });
  tearDown(() => ledger.close());

  String add(domain.TransactionKind kind, int major, int month) =>
      ledger.addManualTransaction(
        kind: kind,
        amountMinor: major * 100,
        occurredAt: DateTime(2026, month, 5, 9),
        accountId: bank,
        description: 'Sample',
      );
  String out(int major, int month) =>
      add(domain.TransactionKind.expense, major, month);
  String into(int major, int month) =>
      add(domain.TransactionKind.income, major, month);

  DebtViewData open(String entry, DebtKind kind) {
    final id = ledger
        .openDebt(
          transactionId: entry,
          kind: kind,
          counterparty: 'Omar Sample',
          note: 'for the secret party',
        )
        .id;
    return SpendWiseController.forTests(ledger).debts
        .firstWhere((it) => it.id == id);
  }

  DebtViewData again(DebtViewData debt) =>
      SpendWiseController.forTests(ledger).debts
          .firstWhere((it) => it.id == debt.id);

  /// What is left, added up from the moves alone.
  int left(DebtViewData debt) => debt.moves
      .fold(
        0,
        (sum, it) => sum + (it.wentToThem ? 1 : -1) * it.amount.minorUnits,
      )
      .abs();

  for (final kind in DebtKind.values) {
    test('$kind: every move, on its own day, adding up to what is left', () {
      final lent = kind == DebtKind.lent;
      final debt = open(lent ? out(900, 1) : into(900, 1), kind);
      expect(debt.moves, hasLength(1));
      // Attached long after it happened, and the later one first.
      for (final (major, month) in [(300, 4), (200, 2)]) {
        ledger.settleDebt(
          debtId: debt.id,
          amountMinor: major * 100,
          transactionId: lent ? into(major, month) : out(major, month),
        );
      }
      ledger.settleDebt(
        debtId: debt.id,
        amountMinor: 10000,
        at: DateTime(2026, 6, 1),
      );
      final now = again(debt);
      expect([for (final it in now.moves) it.at.month], [1, 2, 4, 6]);
      expect(
        [for (final it in now.moves) it.began],
        [true, false, false, false],
      );
      expect(
        [for (final it in now.moves) it.account],
        ['Everyday 4417', 'Everyday 4417', 'Everyday 4417', null],
      );
      expect(now.moves.last.byHand, isTrue);
      expect(now.outstanding.minorUnits, 30000);
      expect(left(now), 30000);
    });
  }

  test('a running total adds up the same way, whichever way it stands', () {
    final debt = open(out(100, 1), DebtKind.lent);
    ledger.joinDebt(debtId: debt.id, transactionId: into(700, 3));
    final extra = out(50, 2);
    ledger.joinDebt(debtId: debt.id, transactionId: extra);
    var now = again(debt);
    expect([for (final it in now.moves) it.at.month], [1, 2, 3]);
    expect(now.outstanding.minorUnits, 55000);
    expect(left(now), 55000);
    expect(loanMessage(now), contains('I owe you PKR 550'));
    expect(loanMessage(now), contains('You gave me PKR 700'));

    ledger.leaveDebt(extra);
    now = again(debt);
    expect(now.moves, hasLength(2), reason: 'taken out, it is no part of it');
    expect(left(now), now.outstanding.minorUnits);
  });

  test('the message is for them, and has nothing that is not theirs', () {
    final debt = open(out(20000, 1), DebtKind.lent);
    ledger.settleDebt(
      debtId: debt.id,
      amountMinor: 500000,
      transactionId: into(5000, 2),
    );
    final message = loanMessage(again(debt), now: DateTime(2026, 3, 1));
    expect(
      message,
      'Omar Sample, as of 1 Mar 2026\n\n'
      '5 Jan 2026: I lent you PKR 20,000\n'
      '5 Feb 2026: You paid back PKR 5,000\n\n'
      'Left to pay back: PKR 15,000',
    );
    expect(message, isNot(contains('4417')));
    expect(message, isNot(contains('secret')));

    ledger.closeDebt(debt.id);
    expect(loanMessage(again(debt)), contains('15,000 was written off.'));
    ledger.reopenDebt(debt.id);
    ledger.settleDebt(debtId: debt.id, amountMinor: 1500000);
    expect(loanMessage(again(debt)), endsWith('All settled.'));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('it is listed, and copied in one tap, at $scale', (
      tester,
    ) async {
      final debt = open(into(9000, 1), DebtKind.holding);
      for (var month = 2; month < 11; month++) {
        ledger.settleDebt(
          debtId: debt.id,
          amountMinor: month * 1000,
          transactionId: out(month * 10, month),
        );
      }
      final model = SpendWiseController.forTests(ledger);
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => sheets.openDebt(
                  context,
                  viewModel: model,
                  debt: model.debts.single,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Held for them'), findsOneWidget);
      expect(find.text('You passed on'), findsNWidgets(4));
      await tester.ensureVisible(find.text('Show 5 more'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show 5 more'));
      await tester.pumpAndSettle();
      expect(find.text('You passed on'), findsNWidgets(9));

      await tester.ensureVisible(find.byTooltip('Share with them'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Share with them'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Copy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(find.text('Copied'), findsOneWidget);
      expect(copied, loanMessage(model.debts.single));
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Copy'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
