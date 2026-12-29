import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/domain/domain.dart' show AccountType;
import 'package:spendwise/features/accounts/account_screen.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/manual_transaction_sheet.dart';

void main() {
  late LocalLedger ledger;
  late SpendWiseController model;
  late String bank;
  var sent = 0;

  final start = DateTime.now().subtract(const Duration(days: 12));
  DateTime day(int n) => start.add(Duration(days: n));

  setUp(() {
    ledger = LocalLedger.openInMemoryForTests();
    bank = ledger.addAccount(
      name: 'Everyday',
      type: AccountType.bank,
      openingBalanceMinor: 10000000,
      accountSuffix: '4821',
    );
    ledger.completeOnboarding();
    model = SpendWiseController.forTests(ledger);
  });
  tearDown(() => ledger.close());

  /// An alert as the bank words it, [left] being what it says is left.
  void alert(
    int n,
    int spent, {
    String? left,
    String at = 'VALLEY MART',
    String more = '',
    String verb = 'debited from',
  }) {
    expect(
      ledger.ingestNotification({
        'packageName': 'com.example.bank',
        'notificationKey': 'k${sent++}',
        'snapshotHash': 's$sent',
        'title': 'Northbank',
        'text':
            'PKR $spent.00 $verb A/C ****4821 at $at $n.$more'
            '${left == null ? '' : ' $left'}',
        'postedAt': day(n).millisecondsSinceEpoch,
      }),
      isTrue,
    );
  }

  String bal(int said) => 'Avl Bal PKR $said.00';

  /// The check as a freshly opened page would make it.
  BankCheckViewData? check() =>
      (model = SpendWiseController.forTests(ledger)).bankCheck(bank);

  test('it agrees while the figures do', () {
    expect(check(), isNull, reason: 'no alert has said anything');
    alert(1, 1000, left: bal(99000));
    expect(check()!.gap, isNull);
    expect(check()!.said.minorUnits, 9900000);
    alert(2, 500);
    expect(
      check()!.at.day,
      day(1).day,
      reason: 'an alert with no balance confirms nothing',
    );
  });

  test('a missed payment is spoken of once a second alert repeats it', () {
    alert(1, 2800, left: bal(97200));
    // 1,450 went out here, and no alert came.
    alert(4, 1000, left: bal(94750));
    expect(check(), isNull, reason: 'one alert may only be early');
    alert(6, 200, left: bal(94550));
    final gap = check()!.gap!;
    expect(gap.missing.minorUnits, -145000);
    expect(gap.before.occurredAt.day, day(1).day);
    expect(gap.after.occurredAt.day, day(4).day);

    ledger.addManualTransaction(
      kind: domain.TransactionKind.expense,
      amountMinor: 145000,
      occurredAt: day(2),
      accountId: bank,
    );
    expect(check()!.gap, isNull, reason: 'put right, so the two agree');
    expect(check()!.said.minorUnits, 9455000);
  });

  test('money that came in unseen is missing the other way', () {
    alert(1, 1000, left: bal(99000));
    alert(2, 1000, left: bal(103000));
    alert(3, 1000, left: bal(102000));
    expect(check()!.gap!.missing.minorUnits, 500000);
  });

  test('two missed payments are shown one at a time', () {
    alert(1, 1000, left: bal(99000));
    alert(3, 1000, left: bal(97300)); // 700 missed
    alert(4, 1000, left: bal(96300));
    alert(6, 1000, left: bal(95000)); // 300 missed
    alert(7, 1000, left: bal(94000));
    expect(check()!.gap!.missing.minorUnits, -30000);
    void add(int minor, int n) => ledger.addManualTransaction(
      kind: domain.TransactionKind.expense,
      amountMinor: minor,
      occurredAt: day(n),
      accountId: bank,
    );
    add(30000, 5);
    expect(check()!.gap!.missing.minorUnits, -70000);
    add(70000, 2);
    expect(check()!.gap, isNull);
  });

  group('it says nothing', () {
    test('where the two have never agreed', () {
      // The opening balance was a guess.
      alert(1, 1000, left: bal(41000));
      alert(2, 1000, left: bal(40000));
      expect(check(), isNull);
    });

    test('when alerts come the wrong way round', () {
      alert(1, 1000, left: bal(99000));
      alert(2, 300, left: bal(98500)); // booked second
      alert(3, 200, left: bal(98800)); // booked first
      expect(check(), isNull);
      alert(4, 500, left: bal(98000));
      expect(check()!.gap, isNull);
    });

    test('of a fee the alert names itself', () {
      alert(1, 1000, left: bal(99000));
      alert(2, 1000, more: ' Fee: PKR 15.00.', left: bal(97985));
      alert(3, 1000, left: bal(96985));
      expect(check(), isNull);
    });

    test('while another alert here waits to be answered', () {
      alert(1, 1000, left: bal(99000));
      ledger.ingestNotification({
        'packageName': 'com.example.bank',
        'notificationKey': 'odd',
        'snapshotHash': 'odd',
        'title': 'Northbank',
        'text': 'A/C ****4821 PKR 700.00 PKR 900.00 transaction processed',
        'postedAt': day(2).millisecondsSinceEpoch,
      });
      expect(ledger.snapshot().unparsedCount, 1);
      alert(3, 1000, left: bal(97300));
      alert(4, 1000, left: bal(96300));
      expect(check(), isNull);
    });

    test('after an entry was taken out by hand', () {
      alert(1, 1000, left: bal(99000));
      alert(2, 700, left: bal(98300));
      alert(3, 1000, left: bal(97300));
      alert(4, 1000, left: bal(96300));
      final gone = ledger.snapshot().transactions.firstWhere(
        (it) => it.amount.minorUnits == 70000,
      );
      ledger.deleteTransaction(gone.id);
      expect(check(), isNull);
    });

    test('once the balance has been set by hand', () {
      alert(1, 1000, left: bal(99000));
      alert(3, 1000, left: bal(97300));
      alert(4, 1000, left: bal(96300));
      expect(check()!.gap, isNotNull);
      ledger.setAccountCurrentBalance(
        id: bank,
        currentBalanceMinor: 9700000,
        targetBalanceMinor: 9630000,
      );
      expect(check(), isNull);
      ledger.ingestNotification({
        'packageName': 'com.example.bank',
        'notificationKey': 'after',
        'snapshotHash': 'after',
        'title': 'Northbank',
        'text':
            'PKR 300.00 debited from A/C ****4821 at CORNER SHOP. '
            'Avl Bal PKR 96,000.00',
        'postedAt': DateTime.now()
            .add(const Duration(minutes: 5))
            .millisecondsSinceEpoch,
      });
      expect(check()!.gap, isNull);
    });

    test('when the missing money is here, dated later', () {
      alert(1, 1000, left: bal(99000));
      alert(3, 1000, left: bal(97300));
      alert(4, 1000, left: bal(96300));
      ledger.addManualTransaction(
        kind: domain.TransactionKind.expense,
        amountMinor: 70000,
        occurredAt: day(5),
        accountId: bank,
      );
      expect(check(), isNull);
    });

    test('of a balance in another currency, or on a card', () {
      alert(1, 1000, left: 'Avl Bal USD 400.00');
      expect(check(), isNull);
      final card = ledger.addAccount(
        name: 'Card',
        type: AccountType.card,
        accountSuffix: '7711',
      );
      ledger.ingestNotification({
        'packageName': 'com.example.bank',
        'notificationKey': 'card',
        'snapshotHash': 'card',
        'title': 'Northbank',
        'text':
            'PKR 100.00 debited from A/C ****7711 at VALLEY MART. '
            'Avl Bal PKR 5,000.00',
        'postedAt': day(2).millisecondsSinceEpoch,
      });
      expect(SpendWiseController.forTests(ledger).bankCheck(card), isNull);
    });
  });

  test('the same alert by app and by text confirms it once', () {
    alert(1, 1000, left: bal(99000));
    alert(3, 1000, left: bal(97300));
    ledger.ingestNotification({
      'packageName': 'com.example.other',
      'notificationKey': 'twin',
      'snapshotHash': 'twin',
      'title': 'Northbank',
      'text':
          'PKR 1000.00 debited from A/C ****4821 at VALLEY MART 3. '
          'Avl Bal PKR 97300.00',
      'postedAt': day(3)
          .add(const Duration(seconds: 20))
          .millisecondsSinceEpoch,
    });
    expect(ledger.snapshot().transactions, hasLength(2));
    expect(check(), isNull);
  });

  group('what counts as a balance', () {
    const parser = domain.NotificationParser(currencies: {'PKR', 'USD'});
    int? read(String text) => parser.statedBalance(text)?.minorUnits;

    for (final (text, minor) in const [
      ('PKR 80.00 debited. Avl Bal: PKR 12,345.00', 1234500),
      ('PKR 80.00 debited. Your new balance is Rs. 500', 50000),
      ('Paid PKR 80 by card 4821. Available balance PKR 500.00', 50000),
      ('PKR 80 sent. Total Bal PKR 500.00, Avlbl Amt PKR 450.00', 50000),
      ('PKR 80 sent. Avl. Bal. PKR 500.00', 50000),
      ('PKR 80 sent. Bal PKR 500.00. Current balance: PKR 500.00', 50000),
    ]) {
      test('"$text"', () => expect(read(text), minor));
    }
    for (final text in const [
      'PKR 80.00 debited at VALLEY MART.',
      'PKR 80.00 debited. Avl Limit PKR 90,000.00',
      'PKR 80.00 debited. Available credit balance PKR 90,000.00',
      'PKR 80.00 debited. Available PKR 500.00',
      'PKR 80.00 debited. Opening balance PKR 580.00',
      'PKR 80.00 debited. Minimum balance PKR 1,000.00',
      'PKR 80.00 debited. Outstanding Bal PKR 4,000.00',
      'PKR 80.00 debited. Loan balance is PKR 4,000.00',
      'PKR 80.00 debited. Avl Bal PKR 500.00 DR',
      'PKR 80.00 debited. Prev. Bal PKR 580.00',
      'PKR 80.00 debited. Bal PKR 500.00. Balance PKR 900.00',
      'Low balance alert: PKR 80.00 debited',
    ]) {
      test('not "$text"', () => expect(read(text), isNull));
    }
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the page says where, and hands the Add sheet what is missing, '
        'at $scale', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      alert(1, 2800, left: bal(97200));
      alert(4, 1000, left: bal(94750));
      alert(6, 200, left: bal(94550));
      model = SpendWiseController.forTests(ledger);
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: AccountScreen(
            viewModel: model,
            account: model.accounts.firstWhere((it) => it.id == bank),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Add the missing 1,450'), 100);
      expect(find.text('The bank said 94,550'), findsOneWidget);
      expect(find.textContaining('1,450 left between these'), findsOneWidget);
      await tester.ensureVisible(find.text('Add the missing 1,450'));
      await tester.pumpAndSettle();
      final before = ledger.snapshot().transactions.length;
      await tester.tap(find.text('Add the missing 1,450'));
      await tester.pumpAndSettle();
      final sheet = tester.widget<ManualTransactionSheet>(
        find.byType(ManualTransactionSheet),
      );
      expect(sheet.startAccountId, bank);
      expect(sheet.startKind, TransactionKind.expense);
      expect(sheet.startAt!.isAfter(day(1)), isTrue);
      expect(sheet.startAt!.isBefore(day(4)), isTrue);
      expect(find.widgetWithText(TextFormField, '1,450'), findsOneWidget);
      expect(ledger.snapshot().transactions, hasLength(before));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('while the two agree there is one line', (tester) async {
    alert(1, 1000, left: bal(99000));
    model = SpendWiseController.forTests(ledger);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: AccountScreen(
          viewModel: model,
          account: model.accounts.firstWhere((it) => it.id == bank),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Same as the bank, '), findsOneWidget);
  });
}
