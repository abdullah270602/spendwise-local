import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/subscriptions.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' show AccountType, TransactionKind;
import 'package:spendwise/features/subscriptions/reminders.dart';
import 'package:spendwise/features/subscriptions/renewals.dart';
import 'package:spendwise/features/subscriptions/subscription_screen.dart';
import 'package:spendwise/main.dart';
import 'package:spendwise/platform/incoming_bridge.dart';
import 'package:spendwise/platform/reminder_bridge.dart';
import 'package:spendwise/security/app_lock.dart';

/// The one notification the app sends: what Android is handed for it, and the
/// switch. The Android half is Reminders.kt. Every name is invented.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const key = 'burn_gym';
  late LocalLedger ledger;
  late SpendWiseController model;
  late String account;
  late bool allowed;
  late List<String> calls;
  late List<Object?> published;

  void pay(DateTime at) => ledger.addManualTransaction(
    kind: TransactionKind.expense,
    amountMinor: 4500000,
    occurredAt: at,
    accountId: account,
    description: 'B.GYM',
    categoryId: 'subscriptions',
  );

  // The finder reads the phone's clock, so every day here is told from today.
  final now = DateTime.now();
  final paidOn = DateTime(now.year, now.month, now.day - 9);
  String written(DateTime day) => DateFormat('yyyy-MM-dd').format(day);

  void start({bool byHand = true}) {
    model = SpendWiseController.forTests(ledger)
      ..answerSubscription(key, true)
      ..paySubscriptionByHand(key, byHand);
  }

  setUp(() {
    allowed = true;
    calls = [];
    published = [];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ReminderBridge.channel, (call) async {
      if (call.method == 'publish') {
        published.add(jsonDecode(call.arguments as String));
        return true;
      }
      calls.add(call.method);
      return allowed;
    });
    addTearDown(() {
      debugToday = null;
      messenger.setMockMethodCallHandler(ReminderBridge.channel, null);
      messenger.setMockMethodCallHandler(IncomingBridge.channel, null);
    });
    ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    account = ledger.addAccount(
      name: 'Northbank',
      type: AccountType.bank,
      openingBalanceMinor: 90000000,
    );
    pay(paidOn);
  });

  List<Object?> days() => remindersFor(model).single['days']! as List;

  group('what Android is handed', () {
    test('nothing, until it is asked for', () {
      start();
      expect(remindersFor(model), isEmpty);
    });

    test('the words, the key and the next days, and nothing else', () {
      start();
      model.remindOfSubscription(key, true);
      final item = model.subscriptions.single;
      final second = renewalAfter(item, item.nextAt);
      expect(remindersFor(model), [
        {
          'key': key,
          'title': 'Burn Gym is yours to pay today',
          'text': 'Last time 45,000, on ${DateFormat('d MMM').format(paidOn)}',
          'days': [
            written(item.nextAt),
            written(second),
            written(renewalAfter(item, second)),
          ],
        },
      ]);
    });

    test('paid, the day moves on to the next', () {
      start();
      final due = model.subscriptions.single.nextAt;
      pay(DateTime(now.year, now.month, now.day));
      start();
      model.remindOfSubscription(key, true);
      // The day it fell due, as the phone would see it that morning.
      debugToday = due;
      expect(days(), isNot(contains(written(due))));
      expect(days(), hasLength(3));
    });

    test('unpaid and past, it is not named again until the next', () {
      start();
      model.remindOfSubscription(key, true);
      final item = model.subscriptions.single;
      debugToday = item.nextAt;
      expect(days().first, written(item.nextAt));
      debugToday = item.nextAt.add(const Duration(days: 1, hours: 2));
      expect(days().first, written(renewalAfter(item, item.nextAt)));
    });

    test('Automatic ends it, and Manual again does not bring it back', () {
      start();
      model.remindOfSubscription(key, true);
      model.paySubscriptionByHand(key, false);
      expect(remindersFor(model), isEmpty);
      model.paySubscriptionByHand(key, true);
      expect(remindersFor(model), isEmpty);
    });

    test('cancelled, or said not to be one, ends it', () {
      start();
      model.remindOfSubscription(key, true);
      model.cancelSubscription(key);
      expect(remindersFor(model), isEmpty);
      model.cancelSubscription(key, undo: true);
      expect(remindersFor(model), hasLength(1));
      model.answerSubscription(key, false);
      expect(remindersFor(model), isEmpty);
    });

    test('is handed over when it changes, and only then', () async {
      start();
      await pumpEventQueue();
      published.clear();
      model.remindOfSubscription(key, true);
      model.setViewPreference('something_else', 'x');
      await pumpEventQueue();
      expect(published, hasLength(1));
      model.cancelSubscription(key);
      await pumpEventQueue();
      expect(published.last, isEmpty);
    });
  });

  group('the switch', () {
    Future<void> open(WidgetTester tester, {double text = 1}) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: ListenableBuilder(
            listenable: model,
            builder: (_, _) => SubscriptionScreen(
              viewModel: model,
              item: model.subscriptions.single,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapSwitch(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        find.byType(Switch),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
    }

    bool on(WidgetTester tester) =>
        tester.widget<Switch>(find.byType(Switch)).value;

    for (final text in [1.0, 2.0]) {
      testWidgets('is off, and asks Android only when put on, text at $text', (
        tester,
      ) async {
        start();
        await open(tester, text: text);
        expect(calls, isEmpty);
        await tapSwitch(tester);
        expect(calls, ['ask']);
        expect(on(tester), isTrue);
        expect(model.remindsOf(key), isTrue);
        await tapSwitch(tester);
        expect(model.remindsOf(key), isFalse);
        expect(tester.takeException(), isNull);
      });

      testWidgets('refused, it goes back and says why, text at $text', (
        tester,
      ) async {
        allowed = false;
        start();
        await open(tester, text: text);
        await tapSwitch(tester);
        expect(on(tester), isFalse);
        expect(model.remindsOf(key), isFalse);
        expect(find.textContaining('Notifications are off'), findsOneWidget);
        await tester.ensureVisible(find.text('Turn them on in settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Turn them on in settings'));
        expect(calls.last, 'openSettings');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('turned off in Android since, it says so', (tester) async {
      allowed = false;
      start();
      model.remindOfSubscription(key, true);
      await open(tester);
      await tester.scrollUntilVisible(
        find.byType(Switch),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Notifications are off'), findsOneWidget);
      expect(calls, ['allowed']);
    });

    testWidgets('is not offered for one that is taken', (tester) async {
      start(byHand: false);
      await open(tester);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(find.byType(Switch), findsNothing);
    });
  });

  group('a tap on it', () {
    Future<void> tapped(WidgetTester tester, String which) async {
      var held = true;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        IncomingBridge.channel,
        (_) async {
          if (!held) return null;
          held = false;
          return {'subscription': which};
        },
      );
      start();
      model.setViewPreference('tour_seen', 'true');
      await tester.pumpWidget(
        SpendWiseApp(
          controller: model,
          lock: AppLockController(preferences: MapLockPreferences()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('opens that subscription', (tester) async {
      await tapped(tester, key);
      expect(find.byType(SubscriptionScreen), findsOneWidget);
    });

    testWidgets('opens only the app when it is gone', (tester) async {
      await tapped(tester, 'gone');
      expect(find.byType(SubscriptionScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
