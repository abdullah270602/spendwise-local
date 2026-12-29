// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/app/subscriptions.dart';
import 'package:spendwise/domain/domain.dart' show AccountType, TransactionKind;
import 'package:spendwise/domain/subscriptions/subscription.dart';
import 'package:spendwise/features/insights/insights_screen.dart';
import 'package:spendwise/features/insights/insights_layout.dart';
import 'package:spendwise/features/subscriptions/renewal_tray.dart';
import 'package:spendwise/features/subscriptions/renewals.dart';
import 'package:spendwise/features/subscriptions/subscription_screen.dart';
import 'package:spendwise/features/subscriptions/subscriptions_screen.dart';
import 'package:spendwise/features/subscriptions/ways_in.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

import 'subscriptions_fixture.dart';
import 'support/money.dart';

void main() {
  late List<(String, bool)> answers;
  setUp(() {
    answers = [];
    debugToday = trayToday;
    debugAnswer = (key, isOne, {undo = false}) => undo
        ? answers.removeWhere((said) => said.$1 == key)
        : answers.add((key, isOne));
  });
  tearDown(() {
    debugSubscriptions = null;
    debugAnswer = null;
    debugToday = null;
    SpendWiseColors.apply(SpendWisePalette.sage, on: Ground.graphite);
  });

  Future<void> open(
    WidgetTester tester,
    List<Subscription> Function(SpendWiseController) items, {
    Widget Function(SpendWiseController)? screen,
    Ground ground = Ground.graphite,
    double text = 1,
    bool still = false,
    Map<String, String> prefs = const {},
  }) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final ledger = LocalLedger.openInMemoryForTests()
      ..completeOnboarding()
      ..seedDemoData();
    addTearDown(ledger.close);
    prefs.forEach(ledger.setViewPreference);
    final model = SpendWiseController.forTests(ledger);
    final list = items(model);
    debugSubscriptions = () => list;
    await tester.pumpWidget(
      MaterialApp(
        theme: ground.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: Scaffold(
          body: screen?.call(model) ?? SubscriptionsScreen(viewModel: model),
        ),
      ),
    );
    if (!still) await tester.pumpAndSettle();
  }

  RenewalTrayState tray(WidgetTester tester) =>
      tester.state(find.byType(RenewalTray));

  group('the sums', () {
    test('a week, a month and a year come to one honest month', () {
      final cost = costAMonth([
        sub('W', 1200, trayToday, cycle: SubscriptionCycle.weekly),
        sub('M', 1000, trayToday),
        sub('Y', 12000, trayToday, cycle: SubscriptionCycle.yearly),
        sub('D', 2000, trayToday, currency: 'USD'),
      ], 'PKR');
      expect(cost, [
        (currency: 'PKR', minor: 5200 + 1000 + 1000),
        (currency: 'USD', minor: 2000),
      ]);
      expect(costWords(cost, 'PKR'), joined('PKR 72 and USD 20'));
    });

    test('one taken on the 31st waits for the end of a short month', () {
      final item = sub('End', 100, DateTime(2026, 1, 31));
      final days = renewalsAhead([item], DateTime(2026, 1, 30), 62).keys;
      expect(days, [
        1,
        daysUntil(DateTime(2026, 2, 28), DateTime(2026, 1, 30)),
        daysUntil(DateTime(2026, 3, 31), DateTime(2026, 1, 30)),
      ]);
    });

    test('a weekly one is on every one of its days', () {
      final item = sub(
        'W',
        100,
        DateTime(2026, 1, 9),
        cycle: SubscriptionCycle.weekly,
      );
      expect(renewalsAhead([item], trayToday, 33).keys, [2, 9, 16, 23, 30]);
    });

    test('one a day behind is due now, not in the past', () {
      final item = sub('Behind', 100, DateTime(2026, 1, 6));
      expect(renewalsAhead([item], trayToday, 20).keys, [0]);
      final (at, items) = nextRenewal([item], trayToday)!;
      expect(renewsWhen(items, at, trayToday), 'is due now');
      expect(standing(item, trayToday), 'Due Tue 6 Jan');
    });

    test('late and ended ones are never on a day', () {
      final items = [
        ...twelve().where((i) => i.state != SubscriptionState.active),
      ];
      expect(renewalsAhead(items, trayToday, 33), isEmpty);
    });
  });

  final cases = <String, List<Subscription>>{
    'twelve': twelve(),
    'few': few(),
    'far': far(),
    'guesses': [...asks(), ...twelve()],
    'currencies': currencies(),
    'none': const [],
  };
  for (final ground in Ground.all) {
    for (final MapEntry(:key, :value) in cases.entries) {
      for (final text in [1.0, 2.0]) {
        testWidgets('$key fits, ${ground.id}, text at $text', (tester) async {
          await open(tester, (_) => value, ground: ground, text: text);
          expect(tester.takeException(), isNull);
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -3000),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('one glance: what a month costs, and what is next', (
    tester,
  ) async {
    await open(tester, (_) => twelve());
    expect(find.text('23,748'), findsOneWidget);
    expect(find.textContaining('Netflix renews tomorrow'), findsOneWidget);
    expect(tray(tester).moving, isFalse);
  });

  testWidgets('dragging reads the days and lets go', (tester) async {
    await open(tester, (_) => twelve());
    final finger = await tester.startGesture(tray(tester).centreOf(6));
    await finger.moveTo(tray(tester).centreOf(7));
    await finger.moveTo(tray(tester).centreOf(8));
    await tester.pumpAndSettle();
    expect(find.text('Thu 15 Jan'), findsOneWidget);
    expect(find.textContaining('Claude.ai renews'), findsOneWidget);
    await finger.moveTo(tray(tester).centreOf(15));
    await tester.pumpAndSettle();
    expect(find.textContaining('Notion and 2 more renew'), findsOneWidget);
    await finger.moveTo(tray(tester).centreOf(10));
    await tester.pumpAndSettle();
    expect(find.text('Nothing renews'), findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text('23,748'), findsOneWidget);
    expect(tray(tester).moving, isFalse);
  });

  testWidgets('a drag up the tray still scrolls the page', (tester) async {
    await open(tester, (_) => twelve());
    final before = tray(tester).centreOf(8);
    await tester.dragFrom(before, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(tray(tester).centreOf(8).dy, lessThan(before.dy - 60));
    expect(find.text('Thu 15 Jan'), findsNothing);
  });

  testWidgets('a tap holds a day, and a second lets it go', (tester) async {
    await open(tester, (_) => twelve());
    await tester.tapAt(tray(tester).centreOf(5));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Spotify and YouTube Premium renew'),
      findsOneWidget,
    );
    await tester.tapAt(tray(tester).centreOf(5));
    await tester.pumpAndSettle();
    expect(find.text('23,748'), findsOneWidget);
  });

  testWidgets('with less motion everything is in place at once', (
    tester,
  ) async {
    await open(tester, (_) => twelve(), still: true);
    expect(tray(tester).moving, isFalse);
    await tester.tapAt(tray(tester).centreOf(8));
    await tester.pump();
    expect(tray(tester).moving, isFalse);
    expect(find.text('Thu 15 Jan'), findsOneWidget);
  });

  testWidgets('a screen reader goes from renewal to renewal', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, (_) => twelve());
    SemanticsNode node() => tester.getSemantics(find.byType(RenewalTray));
    expect(node().value, startsWith('23,748 a month'));
    expect(node().increasedValue, 'tomorrow, Netflix, 1,100');
    tester.semantics.increase(find.semantics.byLabel('Days ahead'));
    await tester.pumpAndSettle();
    expect(node().value, 'tomorrow, Netflix, 1,100');
    expect(node().increasedValue, startsWith('Mon 12 Jan, Spotify, YouTube'));
    handle.dispose();
  });

  testWidgets('a guess answered yes joins the month at once', (tester) async {
    await open(tester, (_) => asks());
    expect(find.text('None confirmed yet', findRichText: true), findsOneWidget);
    expect(find.text('Likely again Sat 24 Jan'), findsOneWidget);
    // On its likely day already, and counted in nothing.
    await tester.tapAt(tray(tester).centreOf(17));
    await tester.pumpAndSettle();
    expect(find.textContaining('Apple.com/bill may renew'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    await tester.tapAt(tray(tester).centreOf(17));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes').first);
    await tester.pumpAndSettle();
    expect(find.text('1,800'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Renews Sat 10 Jan'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(answers, [('orchard meal box', true)]);
  });

  testWidgets('undo puts the question back unanswered', (tester) async {
    await open(tester, (_) => asks());
    await tester.tap(find.text('No').first);
    await tester.pumpAndSettle();
    expect(find.text('Orchard Meal Box'), findsNothing);
    expect(answers, [('orchard meal box', false)]);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Orchard Meal Box'), findsOneWidget);
    expect(answers, isEmpty);
  });

  testWidgets('one opens, and its payments open their entries', (tester) async {
    await open(tester, (model) {
      final entry = model.transactions.first;
      return [
        sub(
          'Netflix',
          110000,
          DateTime(2026, 1, 8),
          before: 80000,
          chargeId: entry.id,
        ),
      ];
    });
    await tester.scrollUntilVisible(
      find.text('Renews tomorrow'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Renews tomorrow'));
    await tester.pumpAndSettle();
    expect(find.text('5,100'), findsOneWidget);
    expect(find.text('13,200'), findsOneWidget);
    expect(find.text('Up from 800 on 8 Dec 2025'), findsOneWidget);
    await tester.tap(find.text('8 Dec 2025'));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionDetailsScreen), findsOneWidget);
    // And the entry knows what it belongs to.
    final line = find.textContaining('Subscription renews tomorrow');
    await tester.ensureVisible(line);
    await tester.pumpAndSettle();
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(find.byType(SubscriptionScreen), findsOneWidget);
  });

  testWidgets('not a subscription, and the way back', (tester) async {
    await open(tester, (_) => few());
    await tester.scrollUntilVisible(
      find.text('Netflix'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Netflix'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Not a subscription'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not a subscription'));
    await tester.pumpAndSettle();
    expect(find.byType(SubscriptionScreen), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(answers, [('netflix', false), ('netflix', true)]);
  });

  testWidgets('Home speaks only within the week', (tester) async {
    Widget line(SpendWiseController model) => RenewsSoon(viewModel: model);
    await open(tester, (_) => few(), screen: line);
    expect(find.byType(Text), findsNothing);
    await open(tester, (_) => twelve(), screen: line);
    await tester.tap(find.textContaining('Netflix renews tomorrow'));
    await tester.pumpAndSettle();
    expect(find.byType(SubscriptionsScreen), findsOneWidget);
  });

  testWidgets('Insights has its row until it is turned off', (tester) async {
    Widget insights(SpendWiseController model) =>
        InsightsScreen(viewModel: model);
    await open(tester, (_) => twelve(), screen: insights);
    await tester.scrollUntilVisible(
      find.byType(SubscriptionsDoor),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('23,748 a month'), findsOneWidget);
    await open(
      tester,
      (_) => twelve(),
      screen: insights,
      prefs: {InsightsPreference.subscriptions: InsightsSubscriptions.off.name},
    );
    await tester.scrollUntilVisible(
      find.text('Change what Insights shows'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(SubscriptionsDoor), findsNothing);
  });

  group('cancelled, with the real finder', () {
    late LocalLedger ledger;
    late SpendWiseController model;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    /// Weekly, so that "a few days ago" is the same on any day of the year.
    Future<void> start(
      WidgetTester tester, {
      required int lastPaid,
      int? cancelled,
      Widget Function(SpendWiseController)? screen,
      double text = 1,
    }) async {
      debugToday = null;
      debugAnswer = null;
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
      addTearDown(ledger.close);
      final account = ledger.addAccount(
        name: 'Northbank',
        type: AccountType.bank,
        openingBalanceMinor: 9000000,
      );
      for (var back = 5; back >= 0; back--) {
        ledger.addManualTransaction(
          kind: TransactionKind.expense,
          amountMinor: 110000,
          occurredAt: DateTime(
            today.year,
            today.month,
            today.day - lastPaid - 7 * back,
            0,
            1,
          ),
          accountId: account,
          description: 'Netflix',
          categoryId: 'subscriptions',
        );
      }
      model = SpendWiseController.forTests(ledger);
      if (cancelled != null) {
        final day = DateTime(today.year, today.month, today.day - cancelled);
        model
          ..answerSubscription('netflix', true)
          ..setViewPreference(
            'subscription_cancelled',
            '{"netflix":["${day.toIso8601String().substring(0, 10)}"]}',
          );
      }
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: Scaffold(
            body: ListenableBuilder(
              listenable: model,
              builder: (_, _) =>
                  screen?.call(model) ?? SubscriptionsScreen(viewModel: model),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a late one is asked about, and undo asks again', (
      tester,
    ) async {
      await start(tester, lastPaid: 11);
      final ask = find.text('Cancelled it?');
      await tester.scrollUntilVisible(
        ask,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(ask);
      await tester.pumpAndSettle();
      expect(ask, findsNothing);
      expect(find.textContaining('Nothing is due'), findsOneWidget);
      expect(model.subscriptionCancelledOn('netflix'), today);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(model.subscriptionCancelledOn('netflix'), isNull);
      expect(ask, findsOneWidget);
    });

    testWidgets('its page says it, and takes it back', (tester) async {
      await start(tester, lastPaid: 2);
      final row = find.text('Netflix');
      await tester.scrollUntilVisible(
        row,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      final say = find.text('I cancelled this');
      await tester.scrollUntilVisible(
        say,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(say);
      await tester.pumpAndSettle();
      expect(say, findsNothing);
      final keep = find.text('I still have this');
      await tester.ensureVisible(keep);
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(tester.element(keep)).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(keep);
      await tester.pumpAndSettle();
      expect(model.subscriptionCancelledOn('netflix'), isNull);
    });

    testWidgets('charged again is the first thing said', (tester) async {
      await start(tester, lastPaid: 2, cancelled: 5, text: 2);
      expect(tester.takeException(), isNull);
      final said = find.textContaining('Netflix charged again on');
      expect(tester.getTopLeft(said).dy, lessThan(200));
      await tester.ensureVisible(find.text('It is cancelled'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('It is cancelled'));
      await tester.pumpAndSettle();
      expect(said, findsNothing);
      expect(model.subscriptions.single.state, SubscriptionState.ended);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(said, findsOneWidget);
    });

    testWidgets('Home says it too, until it is answered', (tester) async {
      Widget home(SpendWiseController model) => RenewsSoon(viewModel: model);
      await start(tester, lastPaid: 2, cancelled: 5, screen: home);
      expect(find.textContaining('after you cancelled'), findsOneWidget);
      model.cancelSubscription('netflix');
      await tester.pumpAndSettle();
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('an entry nobody spotted can be said to be one', (
      tester,
    ) async {
      await start(
        tester,
        lastPaid: 2,
        screen: (model) {
          final id = ledger.snapshot().accounts.first.id;
          if (!model.transactions.any((t) => t.title == 'Chenab Gym')) {
            ledger.addManualTransaction(
              kind: TransactionKind.expense,
              amountMinor: 450000,
              occurredAt: DateTime(today.year, today.month, today.day - 1),
              accountId: id,
              description: 'Chenab Gym',
              categoryId: 'health',
            );
            model = SpendWiseController.forTests(ledger);
          }
          return TransactionDetailsScreen(
            viewModel: model,
            transaction: model.transactions.firstWhere(
              (item) => item.title == 'Chenab Gym',
            ),
          );
        },
      );
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('This is a subscription'));
      await tester.pumpAndSettle();
      expect(find.text('Chenab Gym is a subscription.'), findsOneWidget);
      expect(find.textContaining('Subscription renews'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Subscription renews'), findsNothing);
    });
  });
}
