import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/security/lock_screen.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/manual_transaction_sheet.dart';
import 'package:spendwise/main.dart';
import 'package:spendwise/platform/incoming_bridge.dart';
import 'package:spendwise/security/app_lock.dart';

/// "Add to SpendWise" from another app. The text comes from anywhere, so
/// nothing is kept from it until the owner taps Add. Every message, name and
/// number is invented.
void main() {
  late LocalLedger ledger;
  late SpendWiseController model;
  String? sent;

  final day = DateTime.now().subtract(const Duration(days: 3));
  final written = DateFormat('dd-MM-yyyy').format(day);
  String paid([String on = '']) =>
      'PKR 2,350.00 paid at SAMPLE GREEN MART from your account '
      '**4417$on. Ref 88120.';

  setUp(() {
    ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    for (final (name, digits, currency) in [
      ('Everyday', '1001', 'PKR'),
      ('Joint', '4417', 'PKR'),
      ('Travel', '7003', 'USD'),
    ]) {
      ledger.addAccount(
        name: name,
        type: domain.AccountType.bank,
        accountSuffix: digits,
        openingBalanceMinor: 1000000,
        currency: currency,
      );
    }
    model = SpendWiseController.forTests(ledger)
      ..setViewPreference('tour_seen', 'true');
    sent = null;
  });

  String? account(String? id) =>
      model.accounts.where((it) => it.id == id).firstOrNull?.name;

  group('what is read', () {
    test('the amount, the way, the name, the account and the day', () {
      final read = model.readMessage(paid(' on $written 14:20'));
      expect(read.kind, TransactionKind.expense);
      expect(read.saysWhichWay, isTrue);
      expect(read.amount!.minorUnits, 235000);
      expect(read.amount!.currency, 'PKR');
      expect(read.name, 'SAMPLE GREEN MART');
      expect(account(read.accountId), 'Joint');
      expect(read.at, DateTime(day.year, day.month, day.day, 14, 20));
      expect(ledger.snapshot().transactions, isEmpty);
      expect(ledger.alerts(onlyUnresolved: false), isEmpty);
    });

    test('money in, and no word about which way', () {
      final came = model.readMessage(
        'PKR 9,000 received from SAMPLE PERSON in your account **1001.',
      );
      expect(came.kind, TransactionKind.income);
      final unclear = model.readMessage('SAMPLE MART. Amount Rs. 250. Thanks.');
      expect(unclear.amount!.minorUnits, 25000);
      expect(unclear.saysWhichWay, isFalse);
      expect(unclear.accountId, isNull);
    });

    test('another currency goes to the account that keeps it', () {
      final read = model.readMessage('USD 20.00 paid at SAMPLE CLOUD.');
      expect(read.amount!.currency, 'USD');
      expect(account(read.accountId), 'Travel');
    });

    test('nothing at all is not an error', () {
      for (final text in [
        '',
        'hello',
        '\u0000\u202e',
        '9' * 2000,
        '(' * 2000,
      ]) {
        expect(model.readMessage(text).amount, isNull, reason: text);
      }
    });
  });

  test('it is cut short and only text is kept', () {
    expect(IncomingBridge.plain('a' * 5000), hasLength(2000));
    expect(IncomingBridge.plain('a\u202eb\u0000c\nd'), 'a b c\nd');
  });

  Future<AppLockController> start(
    WidgetTester tester, {
    bool locked = false,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(IncomingBridge.channel, (call) async {
      final text = sent;
      sent = null;
      return text == null ? null : {'text': text};
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(IncomingBridge.channel, null),
    );
    final lock = AppLockController(preferences: MapLockPreferences());
    if (locked) {
      await tester.runAsync(() => lock.enable('2468'));
      lock.lockNow();
    }
    await tester.pumpWidget(SpendWiseApp(controller: model, lock: lock));
    await tester.pumpAndSettle();
    return lock;
  }

  /// What Android says when a message comes while the app is open.
  Future<void> arrived(WidgetTester tester) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      IncomingBridge.channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('arrived')),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  final sheet = find.byType(ManualTransactionSheet);

  testWidgets('a cold start opens the sheet filled in, and saves on Add', (
    tester,
  ) async {
    sent = paid(' on $written 14:20');
    await start(tester);
    expect(sheet, findsOneWidget);
    expect(find.text('Read from your message.'), findsOneWidget);
    expect(find.text('2,350'), findsWidgets);
    expect(find.text('SAMPLE GREEN MART'), findsOneWidget);
    expect(find.text('Joint'), findsWidgets);
    expect(
      find.textContaining('${DateFormat('d MMM').format(day)} '),
      findsOneWidget,
    );
    expect(model.transactions, isEmpty, reason: 'nothing is kept yet');

    await tester.tap(find.text('Add expense'));
    await tester.pumpAndSettle();
    final entry = model.transactions.single;
    expect(entry.title, 'SAMPLE GREEN MART');
    expect(entry.accountName, 'Joint');
    expect(entry.occurredAt, DateTime(day.year, day.month, day.day, 14, 20));
    expect(sheet, findsNothing);
  });

  testWidgets('while it is open, once, and closing it keeps nothing', (
    tester,
  ) async {
    await start(tester);
    expect(sheet, findsNothing);
    sent = paid();
    await arrived(tester);
    expect(sheet, findsOneWidget);
    expect(find.textContaining('no date, so check the day'), findsOneWidget);
    await tester.tapAt(const Offset(180, 40));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    await arrived(tester);
    expect(sheet, findsNothing, reason: 'it was taken');
    expect(model.transactions, isEmpty);
  });

  testWidgets('the lock stays in front of it', (tester) async {
    sent = paid();
    final lock = await start(tester, locked: true);
    expect(find.byType(LockScreen), findsOneWidget);
    expect(find.text('SAMPLE GREEN MART').hitTestable(), findsNothing);
    await tester.runAsync(() => lock.submit('2468'));
    await tester.pumpAndSettle();
    expect(find.text('SAMPLE GREEN MART').hitTestable(), findsOneWidget);
  });

  testWidgets('one that is in the ledger already says so first', (
    tester,
  ) async {
    await model.saveManualTransaction(
      ManualTransactionDraft(
        title: 'Green Mart',
        amount: const MoneyViewData(235000),
        kind: TransactionKind.expense,
        accountId: model.accounts.firstWhere((it) => it.name == 'Joint').id,
        category: 'Groceries',
        occurredAt: day,
      ),
    );
    sent = paid(' on $written');
    await start(tester);
    expect(
      find.text(
        'You may have this already: Green Mart, '
        '${DateFormat('d MMM').format(day)}.',
      ),
      findsOneWidget,
    );
    expect(find.text('Add it anyway'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '2360');
    await tester.pumpAndSettle();
    expect(find.textContaining('You may have this already'), findsNothing);
    expect(find.text('Add expense'), findsOneWidget);
  });

  testWidgets('nothing readable opens it empty, and says so', (tester) async {
    sent = 'See you at the park tomorrow';
    await start(tester, textScale: 2);
    expect(sheet, findsOneWidget);
    expect(find.textContaining('No payment was found'), findsOneWidget);
    expect(find.text('Who or what for'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a currency no account keeps is asked about, not mixed in', (
    tester,
  ) async {
    sent = 'EUR 20.00 paid at SAMPLE CLOUD from your account **4417.';
    await start(tester, textScale: 2);
    expect(find.textContaining('Write what your account paid'), findsOneWidget);
    expect(find.text('20'), findsNothing);
    expect(find.text('PKR  '), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
