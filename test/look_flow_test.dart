import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/accounts/account_screen.dart';
import 'package:spendwise/features/dashboard/dashboard_screen.dart';
import 'package:spendwise/features/looks/flow/accounts_flow.dart';
import 'package:spendwise/features/looks/flow/flow_money.dart';
import 'package:spendwise/features/looks/flow/flow_ribbon.dart';
import 'package:spendwise/features/looks/flow/flow_tiles.dart';
import 'package:spendwise/features/looks/flow/home_flow.dart';
import 'package:spendwise/features/looks/looks.dart';
import 'package:spendwise/features/looks/month_view.dart';

/// Flow draws money as widths and areas. A picture has no text to be wrong
/// in, so what it claims is held here.
void main() {
  Future<SpendWiseController> open(
    WidgetTester tester,
    Widget Function(SpendWiseController) screen, {
    void Function(LocalLedger)? seed,
    Ground ground = Ground.graphite,
    double text = 1,
    bool still = false,
  }) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.runAsync(() async {
      FlowShader.load();
      while (FlowShader.ready.value == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    seed == null ? ledger.seedDemoData() : seed(ledger);
    final model = SpendWiseController.forTests(ledger)
      ..setViewPreference('tour_seen', 'true')
      ..setViewPreference('look_home', Look.flow.name);
    await tester.pumpWidget(const SizedBox());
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
            builder: (_, _) => screen(model),
          ),
        ),
      ),
    );
    return model;
  }

  Widget home(SpendWiseController model) => DashboardScreen(
    viewModel: model,
    onSeeLedger: () {},
    onOpenAccounts: () {},
  );
  Widget accounts(SpendWiseController model) => AccountsFlow(viewModel: model);
  MonthView view(WidgetTester tester) =>
      tester.widget<HomeFlow>(find.byType(HomeFlow)).view;
  MonthRibbonState ribbon(WidgetTester tester) =>
      tester.state<MonthRibbonState>(find.byType(MonthRibbon));

  void month(LocalLedger ledger, int received, Map<String, int> spent) {
    final account = ledger.addAccount(
      name: 'Northbank',
      type: domain.AccountType.bank,
      accountSuffix: '4100',
      openingBalanceMinor: 9000000,
    );
    final now = DateTime.now();
    void add(domain.TransactionKind kind, int minor, String category) =>
        ledger.addManualTransaction(
          kind: kind,
          amountMinor: minor,
          occurredAt: DateTime(now.year, now.month),
          accountId: account,
          description: 'Entry',
          categoryId: category,
        );
    if (received > 0) {
      add(domain.TransactionKind.income, received, 'income');
    }
    spent.forEach((category, minor) {
      add(domain.TransactionKind.expense, minor, category);
    });
  }

  void several(LocalLedger ledger, int count) {
    for (var i = 0; i < count; i++) {
      ledger.addAccount(
        name: i == 3 ? 'An everyday account with a long name' : 'Account $i',
        type: i > 3 && i.isEven
            ? domain.AccountType.savings
            : domain.AccountType.bank,
        accountSuffix: '${4100 + i}',
        openingBalanceMinor: i == 1 ? -210000 : 100000 * i * i * i,
      );
    }
  }

  for (final ground in Ground.all) {
    for (final text in [1.0, 2.0]) {
      testWidgets('both screens fit on ${ground.id} at ${text}x', (
        tester,
      ) async {
        await open(tester, home, ground: ground, text: text);
        await tester.pumpAndSettle();
        expect(find.byType(MonthRibbon), findsOneWidget);
        for (final (received, spent) in [
          (0, {'food': 1500000, 'bills': 200}),
          (1000000, {'food': 1500000, 'bills': 200000}),
          (1000000, <String, int>{}),
        ]) {
          await open(
            tester,
            home,
            ground: ground,
            text: text,
            seed: (ledger) => month(ledger, received, spent),
          );
          await tester.pumpAndSettle();
        }
        for (final count in [1, 2, 6, 12]) {
          await open(
            tester,
            accounts,
            ground: ground,
            text: text,
            seed: (ledger) => several(ledger, count),
          );
          await tester.pumpAndSettle();
          expect(find.text('Account 0', skipOffstage: false), findsOneWidget);
          if (count > 1) {
            expect(find.text('−2,100', skipOffstage: false), findsWidgets);
          }
        }
      });
    }
  }

  testWidgets('the branches add up to what Home says was spent, every day', (
    tester,
  ) async {
    await open(tester, home);
    await tester.pumpAndSettle();
    final month = view(tester);
    for (final named in [1, 2, 4]) {
      final money = FlowMoney(month, named: named);
      var spent = 0;
      for (final (day, close) in month.trail.indexed) {
        spent += close.spent;
        final out = money.to
            .take(money.spending)
            .fold(0, (sum, place) => sum + place.by[day]);
        expect(out, spent, reason: 'day $day');
        // And everything that left, with what is left, is all that came.
        final all = money.to.fold(0, (sum, place) => sum + place.by[day]);
        expect(
          all + close.kept - money.aside[day],
          money.received[day],
          reason: 'day $day',
        );
      }
      expect(spent, month.figures.spent);
    }
  });

  testWidgets('a branch is as wide as its amount', (tester) async {
    await open(
      tester,
      home,
      seed: (ledger) =>
          month(ledger, 8000000, {'food': 2000000, 'bills': 1000000}),
    );
    await tester.pumpAndSettle();
    expect(ribbon(tester).received, closeTo(1, .001));
    expect(ribbon(tester).branches['Food & dining'], closeTo(.25, .001));
    expect(ribbon(tester).branches['Bills & utilities'], closeTo(.125, .001));
    expect(find.text('Still yours'), findsOneWidget);
  });

  testWidgets('overspent and nothing received say so', (tester) async {
    await open(
      tester,
      home,
      seed: (ledger) => month(ledger, 1000000, {'food': 1500000}),
    );
    await tester.pumpAndSettle();
    expect(find.text('Overspent'), findsOneWidget);
    expect(ribbon(tester).received, closeTo(2 / 3, .001));

    await open(
      tester,
      home,
      seed: (ledger) => month(ledger, 0, {'food': 1500000}),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gone so far'), findsOneWidget);
    expect(find.text('Nothing yet'), findsOneWidget);
    expect(ribbon(tester).received, 0);
  });

  test('what was not covered is drawn up from the foot, exactly', () {
    final plan = FlowPlan(
      width: 360,
      widest: const [.5, .3, .2],
      row: 56,
      apart: 3,
    );
    final bands = plan.bands(
      received: .6,
      saved: 0,
      keptPresence: 1,
      head: double.infinity,
      shares: [
        for (final size in [.5, .3, .2])
          (size: size, reach: 1, presence: 1, tone: Colors.red),
      ],
    );
    double wide(bool falls) => bands
        .where((band) => band.falls == falls)
        .fold(0, (sum, band) => sum + band.half * 2);
    expect(wide(true), closeTo(.6 * plan.trunk, .01));
    expect(wide(false), closeTo(.4 * plan.trunk, .01));
  });

  testWidgets('less motion shows the answer at once', (tester) async {
    await open(tester, home, still: true);
    await tester.pump();
    expect(find.text('19,250'), findsOneWidget);
    expect(ribbon(tester).received, closeTo(1, .001));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a phone that cannot run the shader still gets the picture', (
    tester,
  ) async {
    FlowShader.failed.value = true;
    addTearDown(() => FlowShader.failed.value = false);
    await open(tester, home);
    await tester.pump();
    expect(ribbon(tester).received, closeTo(1, .001));
  });

  testWidgets('a finger holds a day and letting go gives today back', (
    tester,
  ) async {
    await open(tester, home);
    await tester.pumpAndSettle();
    final rest = {...ribbon(tester).branches};
    final box = tester.getRect(find.byType(MonthRibbon));
    final finger = await tester.startGesture(box.center);
    await finger.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(view(tester).day, isNotNull);
    await finger.moveTo(box.centerLeft);
    await tester.pumpAndSettle();
    expect(view(tester).day, 0);
    expect(ribbon(tester).branches.values, everyElement(closeTo(0, .001)));

    await finger.up();
    await tester.pumpAndSettle();
    expect(view(tester).day, isNull);
    for (final MapEntry(:key, :value) in rest.entries) {
      expect(ribbon(tester).branches[key], closeTo(value, .001));
    }
  });

  testWidgets('a branch comes forward with its share when it is tapped', (
    tester,
  ) async {
    await open(tester, home);
    await tester.pumpAndSettle();
    final at = tester.getCenter(find.text('19,250'));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(find.text('13% of what\ncame in'), findsOneWidget);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(find.text('Bills & utilities'), findsOneWidget);
  });

  testWidgets('the picture is a slider for a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, home);
    await tester.pumpAndSettle();
    expect(find.semantics.byFlag(SemanticsFlag.isSlider), findsOne);
    handle.dispose();
  });

  test('no tile is larger than one that stands for more', () {
    for (final amounts in [
      [17300000, 2450000, 1200000, 400000],
      [25000000, 8650000],
      [21450000, 1860000, 0],
      [21450000, 9800000, 6400000, -4120000, 1860000, 415000, 32000, 0, 0],
      [for (var i = 12; i > 0; i--) 100000 * i * i],
    ]) {
      final whole = amounts.fold(0, (sum, minor) => sum + minor.abs());
      final tiles = layTiles(
        amounts,
        width: 312,
        scale: 312 * 420 / whole,
        text: 1,
      ).tiles;
      for (var i = 0; i < tiles.length; i++) {
        final tile = tiles[i];
        expect(tile.height, greaterThanOrEqualTo(48));
        expect(tile.width, greaterThanOrEqualTo(48));
        expect(tile.left, greaterThanOrEqualTo(-.01));
        expect(tile.right, lessThanOrEqualTo(312.01));
        for (var j = i + 1; j < tiles.length; j++) {
          expect(tile.overlaps(tiles[j]), isFalse);
          if (amounts[i].abs() == amounts[j].abs()) continue;
          expect(
            tiles[j].width * tiles[j].height,
            lessThanOrEqualTo(tile.width * tile.height * 1.03),
            reason: '$amounts: $j against $i',
          );
        }
      }
    }
  });

  testWidgets('every account opens from its own tile', (tester) async {
    await open(tester, accounts);
    await tester.pumpAndSettle();
    final model = tester
        .widget<AccountsFlow>(find.byType(AccountsFlow))
        .viewModel;
    for (final account in model.accounts) {
      final tile = find.byKey(ValueKey(account.id));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AccountScreen>(find.byType(AccountScreen)).account.id,
        account.id,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a tile is one button that says its name and balance', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, accounts, seed: (ledger) => several(ledger, 2));
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.text('Account 1'));
    expect(node.label, contains('−2,100'));
    expect(node.flagsCollection.isButton, isTrue);
    handle.dispose();
  });
}
