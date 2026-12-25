import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/accounts/account_screen.dart';
import 'package:spendwise/features/dashboard/dashboard_screen.dart';
import 'package:spendwise/features/looks/looks.dart';
import 'package:spendwise/features/looks/month_view.dart';
import 'package:spendwise/features/looks/pool/accounts_pool.dart';
import 'package:spendwise/features/looks/pool/home_pool.dart';
import 'package:spendwise/features/looks/pool/pool_basin.dart';

/// Pool draws money as glaze in a basin. The picture has no text to be wrong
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
      PoolShader.load();
      while (PoolShader.ready.value == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    seed == null ? ledger.seedDemoData() : seed(ledger);
    final model = SpendWiseController.forTests(ledger)
      ..setViewPreference('tour_seen', 'true')
      ..setViewPreference('look_home', Look.pool.name);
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
  Widget accounts(SpendWiseController model) => AccountsPool(viewModel: model);
  MonthView view(WidgetTester tester) =>
      tester.widget<HomePool>(find.byType(HomePool)).view;
  double level(WidgetTester tester) =>
      tester.state<MonthBasinState>(find.byType(MonthBasin)).level;

  void month(LocalLedger ledger, {required int received, required int spent}) {
    final account = ledger.addAccount(
      name: 'Northbank',
      type: domain.AccountType.bank,
      accountSuffix: '4100',
      openingBalanceMinor: 9000000,
    );
    final now = DateTime.now();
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

  void wells(LocalLedger ledger, int count) {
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
        expect(find.byType(MonthBasin), findsOneWidget);
        for (final count in [1, 2, 6, 12]) {
          await tester.pumpWidget(const SizedBox());
          await open(
            tester,
            accounts,
            ground: ground,
            text: text,
            seed: (ledger) => wells(ledger, count),
          );
          await tester.pumpAndSettle();
          expect(find.text('Account 0'), findsOneWidget);
          if (count > 1) expect(find.text('−2,100'), findsWidgets);
        }
      });
    }
  }

  testWidgets('the level is the share still there, and it pours to it', (
    tester,
  ) async {
    await open(
      tester,
      home,
      seed: (ledger) => month(ledger, received: 8000000, spent: 2000000),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(level(tester), lessThan(.05));
    await tester.pumpAndSettle();
    expect(level(tester), closeTo(.75, .001));
  });

  testWidgets('overspent and nothing received both stand below zero', (
    tester,
  ) async {
    await open(
      tester,
      home,
      seed: (ledger) => month(ledger, received: 1000000, spent: 1500000),
    );
    await tester.pumpAndSettle();
    expect(find.text('Overspent'), findsOneWidget);
    expect(level(tester), closeTo(-.5, .001));

    await tester.pumpWidget(const SizedBox());
    await open(
      tester,
      home,
      seed: (ledger) => month(ledger, received: 0, spent: 1500000),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gone so far'), findsOneWidget);
    expect(level(tester), closeTo(-1, .001));
  });

  testWidgets('less motion shows the answer at once', (tester) async {
    await open(
      tester,
      home,
      still: true,
      seed: (ledger) => month(ledger, received: 8000000, spent: 2000000),
    );
    await tester.pump();
    expect(level(tester), closeTo(.75, .001));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a phone that cannot run the shader still gets the level', (
    tester,
  ) async {
    PoolShader.failed.value = true;
    addTearDown(() => PoolShader.failed.value = false);
    await open(
      tester,
      home,
      seed: (ledger) => month(ledger, received: 8000000, spent: 2000000),
    );
    await tester.pump();
    expect(level(tester), closeTo(.75, .001));
  });

  testWidgets('a finger holds a day and letting go gives today back', (
    tester,
  ) async {
    await open(tester, home);
    await tester.pumpAndSettle();
    final rest = level(tester);
    final box = tester.getRect(find.byType(MonthBasin));
    final finger = await tester.startGesture(box.center);
    await finger.moveBy(const Offset(-40, 0));
    await finger.moveBy(const Offset(-100, 0));
    await tester.pump();
    final first = view(tester).day;
    expect(first, isNotNull);
    await finger.moveTo(box.centerLeft);
    await tester.pumpAndSettle();
    expect(view(tester).day, 0);
    final most = view(tester).figures.received;
    expect(level(tester).abs() * most, lessThanOrEqualTo(most.toDouble()));

    await finger.up();
    await tester.pumpAndSettle();
    expect(view(tester).day, isNull);
    expect(level(tester), closeTo(rest, .001));
  });

  testWidgets('a tap holds a day, and tapping it again lets go', (
    tester,
  ) async {
    await open(tester, home);
    await tester.pumpAndSettle();
    final at =
        tester.getRect(find.byType(MonthBasin)).centerLeft +
        const Offset(40, 0);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(view(tester).day, isNotNull);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(view(tester).day, isNull);
  });

  testWidgets('every account opens from its own well', (tester) async {
    await open(tester, accounts);
    await tester.pumpAndSettle();
    final model = tester
        .widget<AccountsPool>(find.byType(AccountsPool))
        .viewModel;
    for (final account in model.accounts) {
      final cell = find.byKey(ValueKey(account.id));
      await tester.ensureVisible(cell);
      await tester.pumpAndSettle();
      // The well itself, not only the words under it.
      await tester.tapAt(tester.getTopLeft(cell) + const Offset(50, 40));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AccountScreen>(find.byType(AccountScreen)).account.id,
        account.id,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a well is one button that says its name and balance', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, accounts, seed: (ledger) => wells(ledger, 2));
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.text('Account 1'));
    expect(node.label, contains('−2,100'));
    expect(node.flagsCollection.isButton, isTrue);
    handle.dispose();
  });
}
