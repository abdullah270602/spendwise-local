import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/models/account.dart';
import 'package:spendwise/domain/models/canonical_transaction.dart' as domain;
import 'package:spendwise/features/accounts/account_plates.dart';
import 'package:spendwise/features/accounts/accounts_screen.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

/// Accounts draws every balance as a plate seen from above. A picture has no
/// text to be wrong in, so what it claims is held here instead.
void main() {
  const table = Size(393, 280);

  AccountViewData account(String id, int rupees, {bool savings = false}) =>
      AccountViewData(
        id: id,
        name: id,
        type: savings ? 'savings' : 'bank',
        suffix: '1234',
        isIncluded: !savings,
        balance: MoneyViewData(rupees * 100),
      );

  test('area is the balance, on one scale for spending and savings', () {
    final plates = setPlates([
      account('small', 10000),
      account('large', 160000, savings: true),
      account('middle', 40000),
    ], table);

    expect(plates.map((p) => p.id), ['large', 'middle', 'small']);
    double area(int i) => plates[i].radius * plates[i].radius;
    expect(area(0) / area(1), closeTo(4, .001));
    expect(area(1) / area(2), closeTo(4, .001));
  });

  test('every plate lies inside the larger one, touching at the foot', () {
    final plates = setPlates([
      account('a', 250000),
      account('b', 173000),
      account('c', 24000),
      account('d', 4000),
    ], table);

    for (var i = 1; i < plates.length; i++) {
      final outer = plates[i - 1], inner = plates[i];
      final apart = (outer.center - inner.center).distance;
      expect(apart + inner.radius, lessThanOrEqualTo(outer.radius + .001));
      expect(
        inner.center.dy + inner.radius,
        closeTo(outer.center.dy + outer.radius, .001),
      );
      expect(apart, greaterThan(1), reason: 'never concentric');
    }
  });

  test('equal balances are equal plates, and still two of them', () {
    final plates = setPlates([
      account('a', 50000),
      account('b', 50000),
      account('c', 50000),
    ], table);

    expect(plates.map((p) => p.radius).toSet(), hasLength(1));
    for (var i = 1; i < plates.length; i++) {
      expect(
        plates[i].center.dy - plates[i - 1].center.dy,
        greaterThan(5),
        reason: 'a crescent a person can see',
      );
    }
    final last = plates.last;
    expect(last.center.dy + last.radius, lessThanOrEqualTo(table.height));
  });

  test('nothing has no plate, nearly nothing has one, a debt is owed', () {
    final plates = setPlates([
      account('empty', 0),
      account('coins', 1),
      account('card', -30000),
      account('main', 90000),
    ], table);

    expect(plates.map((p) => p.id), ['main', 'card', 'coins']);
    expect(plates.map((p) => p.owed), [false, true, false]);
    expect(plates.last.radius, greaterThan(4));
    expect(setPlates([account('empty', 0)], table), isEmpty);
  });

  test('a touch finds the topmost plate under it', () {
    final plates = setPlates([
      account('large', 160000),
      account('middle', 40000),
      account('coins', 1),
    ], table);

    expect(plateAt(plates, plates[0].center), 'middle');
    expect(
      plateAt(plates, Offset(plates[0].center.dx, plates[0].center.dy * .4)),
      'large',
    );
    expect(plateAt(plates, plates[2].center), 'coins');
    expect(
      plateAt(plates, plates[2].center - const Offset(0, 18)),
      'coins',
      reason: 'five pixels is not a target, so it is given a thumb of room',
    );
    expect(plateAt(plates, const Offset(4, 4)), isNull);
  });

  Future<SpendWiseController> open(
    WidgetTester tester, {
    double text = 1,
    double height = 852,
    void Function(LocalLedger)? seed,
  }) async {
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    seed == null ? ledger.seedDemoData() : seed(ledger);
    final model = SpendWiseController.forTests(ledger);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: ListenableBuilder(
            listenable: model,
            builder: (_, _) => AccountsScreen(viewModel: model),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return model;
  }

  testWidgets('touching a plate names it, and touching it again lets go', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Available to spend'), findsOneWidget);
    expect(find.text('Emergency Fund'), findsOneWidget);

    // The top crescent belongs to the largest balance in the demo ledger.
    final crescent =
        tester.getTopLeft(find.byType(AccountPlates)) + const Offset(180, 30);
    await tester.tapAt(crescent);
    await tester.pumpAndSettle();
    expect(find.text('Available to spend'), findsNothing);
    expect(find.text('Emergency Fund'), findsNWidgets(2));

    await tester.tapAt(crescent);
    await tester.pumpAndSettle();
    expect(find.text('Available to spend'), findsOneWidget);
  });

  testWidgets('a balance below zero says so', (tester) async {
    await open(
      tester,
      seed: (ledger) => ledger.addAccount(
        name: 'Card',
        type: AccountType.card,
        accountSuffix: '4821',
        openingBalanceMinor: -210000,
      ),
    );
    expect(find.text('−2,100'), findsOneWidget);
  });

  testWidgets('a row opens its account, and an entry opens from there', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Meezan Current'));
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsOneWidget);
    expect(find.text('Al-Fatah'), findsOneWidget);
    expect(find.text('K-Electric bill'), findsNothing, reason: 'only a few');

    await tester.scrollUntilVisible(find.textContaining('All '), 200);
    await tester.tap(find.textContaining('All '));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('K-Electric bill'), 200);

    await tester.tap(find.text('K-Electric bill'));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionDetailsScreen), findsOneWidget);
  });

  testWidgets('removing an account closes its page and can be undone', (
    tester,
  ) async {
    final model = await open(tester, height: 1600);
    await tester.tap(find.text('SadaPay'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove account').last);
    await tester.pumpAndSettle();

    expect(model.accounts.map((a) => a.name), isNot(contains('SadaPay')));
    expect(find.text('Recent'), findsNothing, reason: 'the page has closed');
    // Both ways back: the undo now, and the line that is there tomorrow.
    expect(find.text('Restore'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(model.accounts.map((a) => a.name), contains('SadaPay'));
  });

  testWidgets('money held for somebody comes off, and the screen says so', (
    tester,
  ) async {
    final model = await open(
      tester,
      height: 1600,
      seed: (ledger) {
        final bank = ledger.addAccount(
          name: 'Everyday',
          type: AccountType.bank,
          accountSuffix: '4821',
        );
        ledger.addManualTransaction(
          kind: domain.TransactionKind.income,
          amountMinor: 5000000,
          occurredAt: DateTime.now(),
          accountId: bank,
          description: 'From Bilal',
        );
      },
    );
    expect(find.text('50,000'), findsNWidgets(2));

    await model.openDebt(
      transactionId: model.transactions.single.id,
      kind: DebtKind.holding,
      counterparty: 'Bilal',
    );
    await tester.pumpAndSettle();
    expect(find.text('0'), findsWidgets);
    expect(find.text('Without 50,000 held for someone else'), findsOneWidget);
    expect(find.text('Holding for someone'), findsOneWidget);
  });

  for (final text in [1.0, 2.0]) {
    testWidgets('nothing overflows at 360dp and ${text}x text', (tester) async {
      await open(tester, text: text);
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 4000));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Add account'));
      await tester.pumpAndSettle();
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Meezan Current'), 200);
      await tester.tap(find.text('Meezan Current'));
      await tester.pumpAndSettle();
      for (final setting in [
        'Adjust balance',
        'Edit account',
        'Notification sources',
        'Remove account',
      ]) {
        await tester.scrollUntilVisible(find.text(setting), 200);
        await tester.pumpAndSettle();
        await tester.tap(find.text(setting));
        await tester.pumpAndSettle();
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }
}
