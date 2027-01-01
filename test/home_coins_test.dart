import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/core/now.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/dashboard/coins/coin_kit.dart';
import 'package:spendwise/features/dashboard/coins/home_coins.dart';
import 'package:spendwise/features/dashboard/coins/month_coins.dart';
import 'package:spendwise/features/dashboard/dashboard_screen.dart';
import 'package:spendwise/features/dashboard/home_savings.dart';
import 'package:spendwise/features/dashboard/month_trail.dart';
import 'package:spendwise/features/dashboard/month_view.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'light_mode_fixture.dart';

/// Home counts the month in coins. The picture has no text to be wrong in, so
/// what it claims is held here.
/// A finger that rests on a picture before it moves is reading it.
const _landed = Duration(milliseconds: 200);

void main() {
  // A month with all of the demo's entries behind it.
  setUp(() => debugNow = DateTime(2026, 5, 31, 12));
  tearDown(() => debugNow = null);

  Widget home(SpendWiseViewModel model) => DashboardScreen(
    viewModel: model,
    onSeeLedger: () {},
    onOpenAccounts: () {},
  );
  int? day(WidgetTester tester) =>
      tester.state<HomeCoinsState>(find.byType(HomeCoins)).day;
  CoinTableState table(WidgetTester tester) =>
      tester.state<CoinTableState>(find.byType(CoinTable));
  ({int left, int aside, int gone, double hole}) standing(
    WidgetTester tester,
  ) => table(tester).standing;

  Future<SpendWiseController> open(
    WidgetTester tester, {
    void Function(LocalLedger)? seed,
    Ground ground = Ground.graphite,
    double text = 1,
    bool still = false,
    bool wait = true,
  }) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.runAsync(() async {
      CoinShaders.load();
      while (wait && CoinShaders.ready.value == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    seed == null ? ledger.seedDemoData() : seed(ledger);
    final model = SpendWiseController.forTests(ledger)
      ..setViewPreference('tour_seen', 'true');
    await tester.pumpWidget(
      MaterialApp(
        theme: ground.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: model,
            builder: (_, _) => home(model),
          ),
        ),
      ),
    );
    return model;
  }

  void month(LocalLedger ledger, {required int received, required int spent}) {
    final account = ledger.addAccount(
      name: 'Northbank',
      type: domain.AccountType.bank,
      accountSuffix: '4100',
      openingBalanceMinor: 9000000,
    );
    final now = clockNow();
    for (final (kind, minor) in [
      (domain.TransactionKind.income, received),
      (domain.TransactionKind.expense, spent),
    ]) {
      if (minor == 0) continue;
      ledger.addManualTransaction(
        kind: kind,
        amountMinor: minor,
        occurredAt: DateTime(now.year, now.month),
        accountId: account,
        description: 'Entry',
        categoryId: kind == domain.TransactionKind.income
            ? 'income'
            : 'groceries',
      );
    }
  }

  ManualTransactionDraft spent(SpendWiseController model, int minor) =>
      ManualTransactionDraft(
        title: 'Laptop repair',
        amount: MoneyViewData(minor),
        kind: TransactionKind.expense,
        accountId: model.accounts.first.id,
        category: 'Shopping',
        occurredAt: clockNow(),
      );

  for (final ground in Ground.all) {
    for (final text in [1.0, 2.0]) {
      testWidgets('fits on ${ground.id} at ${text}x', (tester) async {
        for (final (received, spent) in [
          (8000000, 2000000),
          (512345600, 230000000),
          (1000000, 1500000),
          (0, 2300000),
          (8000000, 0),
        ]) {
          await tester.pumpWidget(const SizedBox());
          await open(
            tester,
            ground: ground,
            text: text,
            seed: (ledger) => month(ledger, received: received, spent: spent),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          for (final name in [
            if (spent > 0) 'Gone',
            if (received > spent) 'Left',
          ]) {
            final box = tester.getRect(find.text(name).last);
            expect(box.left, greaterThanOrEqualTo(0));
            expect(box.right, lessThanOrEqualTo(360));
          }
        }
        for (final style in HomeSavingsStyle.values) {
          await tester.pumpWidget(const SizedBox());
          await open(
            tester,
            ground: ground,
            text: text,
            seed: (ledger) => ledger
              ..seedDemoData()
              ..setViewPreference('home_savings', style.id)
              ..setViewPreference('home_categories', 'all'),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      });
    }
  }

  testWidgets('twenty coins come in, and what was spent crosses over', (
    tester,
  ) async {
    await open(
      tester,
      seed: (ledger) => month(ledger, received: 8000000, spent: 2000000),
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(standing(tester).left, 0);
    var fullest = 0;
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (standing(tester).left > fullest) fullest = standing(tester).left;
    }
    expect(fullest, 20);
    expect(standing(tester), (left: 15, aside: 0, gone: 5, hole: 0.0));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a little spent is one coin, and nearly all leaves one', (
    tester,
  ) async {
    for (final (spent, left, gone) in [(1000, 19, 1), (7999000, 1, 19)]) {
      await tester.pumpWidget(const SizedBox());
      await open(
        tester,
        seed: (ledger) => month(ledger, received: 8000000, spent: spent),
      );
      await tester.pumpAndSettle();
      expect(standing(tester).left, left);
      expect(standing(tester).gone, gone);
    }
  });

  testWidgets('overspent leaves a hole, and nothing received only what went', (
    tester,
  ) async {
    await open(
      tester,
      seed: (ledger) => month(ledger, received: 1000000, spent: 1500000),
    );
    await tester.pumpAndSettle();
    expect(find.text('Overspent'), findsOneWidget);
    expect(standing(tester).left, 0);
    expect(standing(tester).gone, 20);
    expect(standing(tester).hole, closeTo(20 / 3, .01));

    await tester.pumpWidget(const SizedBox());
    await open(
      tester,
      seed: (ledger) => month(ledger, received: 0, spent: 1500000),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nothing has come in yet'), findsOneWidget);
    expect(standing(tester).gone, 20);
  });

  testWidgets('less motion shows the answer at once', (tester) async {
    await open(
      tester,
      still: true,
      seed: (ledger) => month(ledger, received: 8000000, spent: 2000000),
    );
    await tester.pump();
    expect(standing(tester).left, 15);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a phone that cannot run the shader still gets the coins', (
    tester,
  ) async {
    final painter = CoinShaders.ready.value;
    CoinShaders.ready.value = null;
    CoinShaders.failed.value = true;
    addTearDown(() {
      CoinShaders.failed.value = false;
      CoinShaders.ready.value = painter;
    });
    await open(
      tester,
      wait: false,
      seed: (ledger) => month(ledger, received: 8000000, spent: 2000000),
    );
    await tester.pump();
    expect(standing(tester).left, 15);
  });

  testWidgets('savings are named and stand on their own when asked for', (
    tester,
  ) async {
    final model = await open(tester);
    model.setViewPreference('home_savings', 'siblings');
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('20,000'), findsOneWidget);
    expect(find.text('and 15,000 lent'), findsOneWidget);
    expect(standing(tester), (left: 11, aside: 5, gone: 4, hole: 0.0));
  });

  testWidgets('a finger holds a day and letting go gives today back', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpAndSettle();
    final rest = standing(tester);
    final box = tester.getRect(find.byType(CoinTable));
    final finger = await tester.startGesture(box.center);
    await finger.moveBy(const Offset(-40, 0), timeStamp: _landed);
    await finger.moveBy(const Offset(-100, 0));
    await tester.pump();
    final first = day(tester);
    expect(first, isNotNull);
    await finger.moveTo(box.centerLeft);
    await tester.pumpAndSettle();
    expect(day(tester), 0);
    // Everything that came in is still on the left on the first day.
    expect(standing(tester), (left: 20, aside: 0, gone: 0, hole: 0.0));

    await finger.up();
    await tester.pumpAndSettle();
    expect(day(tester), isNull);
    expect(standing(tester), rest);
  });

  testWidgets('a tap holds a day, and tapping it again lets go', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpAndSettle();
    final at =
        tester.getRect(find.byType(CoinTable)).centerLeft + const Offset(40, 0);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(day(tester), isNotNull);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(day(tester), isNull);
  });

  group('nothing jumps', () {
    testWidgets('when a finger does not wait for the coins to land', (
      tester,
    ) async {
      for (var ms = 40; ms < 1900; ms += 170) {
        await tester.pumpWidget(const SizedBox());
        await open(tester);
        for (var at = 0; at < ms; at += 10) {
          await tester.pump(const Duration(milliseconds: 10));
        }
        final before = standing(tester);
        final flying = table(tester).motion.flying;
        final box = tester.getRect(find.byType(CoinTable));
        final finger = await tester.startGesture(box.center);
        await finger.moveBy(const Offset(-40, 0), timeStamp: _landed);
        await finger.moveTo(box.topLeft + const Offset(4, 60));
        expect(day(tester), 0);
        expect(standing(tester), before, reason: 'at $ms ms');
        expect(table(tester).motion.flying, flying, reason: 'at $ms ms');
        await tester.pumpAndSettle();
        expect(standing(tester), (left: 20, aside: 0, gone: 0, hole: 0.0));
        await finger.up();
        await tester.pumpAndSettle();
        expect(standing(tester), (left: 11, aside: 5, gone: 4, hole: 0.0));
      }
    });

    testWidgets('and coming back to Home moves only what has changed', (
      tester,
    ) async {
      final model = await open(tester);
      await tester.pumpAndSettle();
      final before = standing(tester);

      Future<void> comeBack() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: home(model))));
      }

      await comeBack();
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(standing(tester), before);
      }
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      await model.saveManualTransaction(spent(model, 1600000));
      await comeBack();
      expect(standing(tester), before);
      await tester.pumpAndSettle();
      expect(standing(tester), (left: 9, aside: 5, gone: 6, hole: 0.0));
    });
  });

  testWidgets('a rebuild that is not about money does not hurry the coins', (
    tester,
  ) async {
    final model = await open(tester);
    await tester.pump(const Duration(milliseconds: 100));
    model.setViewPreference('unrelated', 'true');
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(standing(tester).left, lessThan(20));
    expect(standing(tester).gone, 0);
    await tester.pumpAndSettle();
  });

  testWidgets('a new expense turns its coin over while Home is open', (
    tester,
  ) async {
    final taps = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') taps.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final model = await open(tester);
    await tester.pumpAndSettle();
    expect(taps, hasLength(2), reason: 'all of it in, then what was spent');
    taps.clear();

    await model.saveManualTransaction(spent(model, 1600000));
    var flown = 0;
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final now = standing(tester), flying = table(tester).motion.flying;
      expect(now.left + now.aside + now.gone + flying, 20);
      flown = flying > flown ? flying : flown;
    }
    expect(flown, inInclusiveRange(1, 2));
    await tester.pumpAndSettle();
    expect(standing(tester), (left: 9, aside: 5, gone: 6, hole: 0.0));
    expect(taps, ['HapticFeedbackType.lightImpact']);
  });

  testWidgets('the places add up to what came in, on every day', (
    tester,
  ) async {
    for (final style in HomeSavingsStyle.values) {
      final ledger = LocalLedger.openInMemoryForTests()
        ..completeOnboarding()
        ..seedDemoData();
      addTearDown(ledger.close);
      final model = SpendWiseController.forTests(ledger);
      final figures = homeFigures(model);
      final month = MonthCoins(
        MonthView(
          figures: figures,
          trail: monthTrail(model, figures),
          days: 31,
          style: style,
          height: 200,
        ),
      );
      for (final at in month.evenings) {
        expect(at.left + at.aside + at.gone, at.came, reason: style.id);
      }
    }
  });

  testWidgets('steps by day for a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: home(_FakeViewModel(homePeriod: HomePeriod.lastSevenDays)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.semantics.decrease(
      find.semantics.byValue(RegExp('2,500 still yours')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Still yours, '), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a day held speaks for every figure, and a quiet day answers', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: home(_FakeViewModel(homePeriod: HomePeriod.lastSevenDays)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2,500'), findsOneWidget);
    final box = tester.getRect(find.byType(CoinTable));
    final finger = await tester.startGesture(
      box.topCenter + const Offset(0, 80),
    );
    await finger.moveBy(const Offset(-30, 0), timeStamp: _landed);
    await finger.moveTo(box.topLeft + const Offset(10, 80));
    await tester.pumpAndSettle();
    expect(find.textContaining('Still yours, '), findsOneWidget);
    expect(find.text('2,500'), findsNothing, reason: 'nothing had come in yet');
    expect(table(tester).motion.spot, 0);

    // Nothing moved on the days between, but the bead goes with the finger.
    final still = standing(tester);
    await finger.moveTo(box.topLeft + Offset(box.width / 2, 80));
    await tester.pump(const Duration(milliseconds: 16));
    expect(table(tester).motion.spot, closeTo(3, .2));
    expect(standing(tester), still);

    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text('Still yours'), findsOneWidget);
    expect(find.text('2,500'), findsOneWidget);
  });

  group('the trail', () {
    test('ends on exactly the figure Home prints', () {
      final model = _FakeViewModel();
      final figures = homeFigures(model);
      final trail = monthTrail(model, figures);
      expect(trail.last.kept, figures.kept);
      expect(trail.last.saved, figures.saved);
      expect(trail.fold<int>(0, (t, d) => t + d.received), figures.received);
      expect(trail.fold<int>(0, (t, d) => t + d.spent), figures.spent);
    });

    test('has one evening per day, across a clock change or not', () {
      final model = _FakeViewModel();
      for (final month in [3, 10, 11]) {
        final trail = monthTrail(
          model,
          HomeFigures(
            currency: 'PKR',
            received: 0,
            spent: 0,
            kept: 0,
            saved: 0,
            held: 0,
            from: DateTime(2026, month),
            to: DateTime(2026, month + 1),
          ),
        );
        expect(trail, hasLength(DateTime(2026, month + 1, 0).day));
      }
    });

    test('knows how much of the period is still to come', () {
      HomeFigures upTo(DateTime from, DateTime to) => HomeFigures(
        currency: 'PKR',
        received: 0,
        spent: 0,
        kept: 0,
        saved: 0,
        held: 0,
        from: from,
        to: to,
      );
      expect(
        daysInPeriod(
          HomePeriod.calendarMonth,
          upTo(DateTime(2026, 9), DateTime(2026, 9, 4)),
        ),
        30,
      );
      expect(
        daysInPeriod(
          HomePeriod.lastSevenDays,
          upTo(DateTime(2026, 9, 3), DateTime(2026, 9, 10)),
        ),
        7,
      );
      expect(
        daysInPeriod(
          const HomePeriod(kind: HomePeriodKind.dayRange, startDay: 25),
          upTo(DateTime(2026, 9, 25), DateTime(2026, 9, 28)),
        ),
        30,
        reason: 'a payday cycle runs to the next payday',
      );
    });
  });
}

/// 4,000 in and 1,500 out, both today.
class _FakeViewModel extends LightModeFixture {
  _FakeViewModel({this.homePeriod = HomePeriod.calendarMonth});

  @override
  final HomePeriod homePeriod;

  @override
  List<TransactionViewData> get transactions => [
    TransactionViewData(
      id: 'in',
      title: 'Salary',
      subtitle: '',
      amount: const MoneyViewData(400000),
      kind: TransactionKind.income,
      occurredAt: clockNow(),
      category: 'Salary',
      accountId: 'bank',
    ),
    TransactionViewData(
      id: 'out',
      title: 'Groceries',
      subtitle: '',
      amount: const MoneyViewData(-150000),
      kind: TransactionKind.expense,
      occurredAt: clockNow(),
      category: 'Groceries',
      accountId: 'bank',
    ),
  ];
}
