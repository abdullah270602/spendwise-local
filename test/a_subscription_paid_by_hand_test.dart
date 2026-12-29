import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/subscriptions.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' show AccountType, TransactionKind;
import 'package:spendwise/domain/subscriptions/subscription.dart';
import 'package:spendwise/domain/subscriptions/subscription_finder.dart';
import 'package:spendwise/features/subscriptions/subscription_screen.dart';
import 'package:spendwise/features/subscriptions/subscriptions_screen.dart';
import 'package:spendwise/features/subscriptions/ways_in.dart';
import 'package:spendwise/widgets/shape_kit.dart';

void main() {
  SubscriptionCharge paid(
    int month,
    int day, {
    int minor = 1000000,
    bool sent = true,
    String payee = 'B.GYM',
  }) => SubscriptionCharge(
    id: '$payee $month/$day $minor',
    payee: payee,
    at: DateTime(2026, month, day, 11),
    minor: minor,
    currency: 'PKR',
    category: 'Gym',
    sent: sent,
  );

  Subscription? gym(
    List<SubscriptionCharge> charges,
    DateTime now, {
    Map<String, bool> byHand = const {},
    Map<String, bool> answers = const {'burn_gym': true},
  }) => findSubscriptions(
    charges,
    now: now,
    answers: answers,
    byHand: byHand,
  ).firstOrNull;

  group('the finder', () {
    test('one transfer, once said to be one, is due a month later', () {
      final item = gym([paid(3, 29)], DateTime(2026, 3, 29))!;
      expect((item.name, item.byHand), ('Burn Gym', true));
      expect(item.nextAt, DateTime(2026, 4, 29));
      expect(gym([paid(3, 29)], DateTime(2026, 3, 29), answers: {}), isNull);
    });

    test('paid early and late, every payment counts', () {
      final item = gym([
        paid(1, 3),
        paid(2, 12),
        paid(3, 1),
        paid(5, 20),
      ], DateTime(2026, 5, 21))!;
      expect(item.charges, hasLength(4));
      expect(item.nextAt, DateTime(2026, 6, 20));
      expect(item.cycle, SubscriptionCycle.monthly);
    });

    test('a drink from the same gym is not its membership', () {
      final item = gym([
        paid(3, 2),
        paid(4, 2),
        paid(4, 9, minor: 25000),
      ], DateTime(2026, 4, 10))!;
      expect(item.minor, 1000000);
      expect(item.nextAt, DateTime(2026, 5, 2));
    });

    test('is unpaid from the day after, and over a month later', () {
      SubscriptionState on(int month, int day) =>
          gym([paid(3, 2)], DateTime(2026, month, day))!.state;
      expect(on(4, 2), SubscriptionState.active);
      expect(on(4, 3), SubscriptionState.late);
      expect(on(5, 1), SubscriptionState.late);
      expect(on(5, 2), SubscriptionState.ended);
    });

    test('the owner has the last word, both ways', () {
      final sent = [paid(3, 2)];
      final now = DateTime(2026, 4, 3);
      final automatic = gym(sent, now, byHand: {'burn_gym': false})!;
      expect(automatic.byHand, isFalse);
      expect(automatic.state, SubscriptionState.active);
      final taken = [paid(3, 2, sent: false)];
      expect(gym(taken, now)!.byHand, isFalse);
      expect(gym(taken, now, byHand: {'burn_gym': true})!.byHand, isTrue);
    });

    test('nothing else changes for the ones that are taken', () {
      final item = findSubscriptions([
        for (final month in [1, 2, 3])
          paid(month, 5, payee: 'Netflix', minor: 110000, sent: false),
      ], now: DateTime(2026, 3, 6)).single;
      expect((item.byHand, item.nextAt), (false, DateTime(2026, 4, 5)));
    });
  });

  group('the screens', () {
    late SpendWiseController model;
    final now = DateTime.now();

    Future<void> start(
      WidgetTester tester,
      int daysAgo,
      Widget Function() screen, {
      double text = 1,
    }) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
      addTearDown(ledger.close);
      ledger.addManualTransaction(
        kind: TransactionKind.expense,
        amountMinor: 1000000,
        occurredAt: DateTime(now.year, now.month, now.day - daysAgo, 0, 1),
        accountId: ledger.addAccount(
          name: 'Northbank',
          type: AccountType.bank,
          openingBalanceMinor: 9000000,
        ),
        description: 'B.GYM',
        categoryId: 'subscriptions',
      );
      model = SpendWiseController.forTests(ledger)
        ..answerSubscription('burn_gym', true);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: SpendWiseTheme.dark,
          home: Scaffold(
            body: ListenableBuilder(
              listenable: model,
              builder: (_, _) =>
                  RepaintBoundary(key: const Key('shot'), child: screen()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final text in [1.0, 2.0]) {
      testWidgets('its page is where it is said, text at $text', (
        tester,
      ) async {
        await start(
          tester,
          3,
          () => SubscriptionScreen(
            viewModel: model,
            item: model.subscriptions.single,
          ),
          text: text,
        );
        expect(find.textContaining('Renews'), findsOneWidget);
        final toggle = find.byType(ViewToggle);
        await tester.scrollUntilVisible(
          toggle,
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Manual'));
        await tester.pumpAndSettle();
        expect(model.subscriptions.single.byHand, isTrue);
        expect(find.textContaining('Home says when it is due'), findsOneWidget);
        await tester.tap(find.text('Automatic'));
        await tester.pumpAndSettle();
        expect(model.subscriptions.single.byHand, isFalse);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('unpaid, Home and the list say so and ask nothing', (
      tester,
    ) async {
      await start(tester, 33, () => RenewsSoon(viewModel: model));
      model.paySubscriptionByHand('burn_gym', true);
      await tester.pumpAndSettle();
      expect(find.textContaining('not paid yet'), findsOneWidget);
      await tester.tap(find.textContaining('not paid yet'));
      await tester.pumpAndSettle();
      expect(find.byType(SubscriptionsScreen), findsOneWidget);
      expect(find.text('Cancelled it?'), findsNothing);
    });

    testWidgets('due soon, Home says whose it is to pay', (tester) async {
      await start(tester, 27, () => RenewsSoon(viewModel: model));
      model.paySubscriptionByHand('burn_gym', true);
      await tester.pumpAndSettle();
      expect(find.textContaining('is yours to pay'), findsOneWidget);
    });

    testWidgets('an alert that says "sent to" is enough', (tester) async {
      expect(sentByOwner('PKR 10,000.00 sent to B.GYM as RAAST payment'), true);
      expect(sentByOwner('You spent Rs. 1,016 online at Google'), false);
      expect(sentByOwner('PKR 120 debited as ZONG PREPAID'), false);
    });
  });
}
