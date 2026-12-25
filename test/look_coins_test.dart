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
import 'package:spendwise/features/looks/coins/accounts_coins.dart';
import 'package:spendwise/features/looks/coins/home_coins.dart';
import 'package:spendwise/features/looks/coins/coin_kit.dart';

/// Coins draws money as stacks of coins. The picture has no text to be wrong
/// in, so what it claims is held here.
void main() {
  Future<SpendWiseController> open(
    WidgetTester tester,
    Widget Function(SpendWiseController) screen, {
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
      ..setViewPreference('tour_seen', 'true')
      ..setViewPreference('look_home', Look.coins.name);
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
  Widget accounts(SpendWiseController model) => AccountsCoins(viewModel: model);
  MonthView view(WidgetTester tester) =>
      tester.widget<HomeCoins>(find.byType(HomeCoins)).view;
  ({int left, int saved, int gone, double hole}) standing(
    WidgetTester tester,
  ) => tester.state<CoinTableState>(find.byType(CoinTable)).standing;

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

  void many(LocalLedger ledger, int count) {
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
        expect(find.byType(CoinTable), findsOneWidget);
        for (final count in [1, 2, 6, 12]) {
          await tester.pumpWidget(const SizedBox());
          await open(
            tester,
            accounts,
            ground: ground,
            text: text,
            seed: (ledger) => many(ledger, count),
          );
          await tester.pumpAndSettle();
          expect(find.text('Account 0'), findsOneWidget);
          if (count > 1) expect(find.text('−2,100'), findsOneWidget);
        }
      });
    }
  }

  testWidgets('twenty coins come in, and what was spent crosses over', (
    tester,
  ) async {
    await open(
      tester,
      home,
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
    expect(standing(tester), (left: 15, saved: 0, gone: 5, hole: 0.0));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a little spent is one coin, and nearly all leaves one', (
    tester,
  ) async {
    for (final (spent, left, gone) in [(1000, 19, 1), (7999000, 1, 19)]) {
      await tester.pumpWidget(const SizedBox());
      await open(
        tester,
        home,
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
      home,
      seed: (ledger) => month(ledger, received: 1000000, spent: 1500000),
    );
    await tester.pumpAndSettle();
    expect(find.text('Overspent'), findsWidgets);
    expect(standing(tester).left, 0);
    expect(standing(tester).gone, 20);
    expect(standing(tester).hole, closeTo(20 / 3, .01));

    await tester.pumpWidget(const SizedBox());
    await open(
      tester,
      home,
      seed: (ledger) => month(ledger, received: 0, spent: 1500000),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gone so far'), findsOneWidget);
    expect(standing(tester).gone, 20);
  });

  testWidgets('less motion shows the answer at once', (tester) async {
    await open(
      tester,
      home,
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
      home,
      wait: false,
      seed: (ledger) => month(ledger, received: 8000000, spent: 2000000),
    );
    await tester.pump();
    expect(standing(tester).left, 15);
  });

  testWidgets('savings are named and stand on their own when asked for', (
    tester,
  ) async {
    final model = await open(tester, home);
    model.setViewPreference('home_savings', 'siblings');
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    expect(standing(tester).saved, greaterThan(0));
  });

  testWidgets('a balance is as many coins as it is worth', (tester) async {
    await open(tester, accounts, seed: (ledger) => many(ledger, 6));
    await tester.pumpAndSettle();
    final state = tester.state<AccountsCoinsState>(find.byType(AccountsCoins));
    final all = state.viewModel.accounts;
    final most = all
        .map((item) => item.balance.minorUnits.abs())
        .reduce((a, b) => a > b ? a : b);
    for (final account in all) {
      final minor = account.balance.minorUnits;
      final height = state.stacks[account.id]!.height;
      expect(height.sign, minor.sign);
      expect(height, closeTo(minor / most * CoinStack.most, .31));
    }
  });

  testWidgets('a finger holds a day and letting go gives today back', (
    tester,
  ) async {
    await open(tester, home);
    await tester.pumpAndSettle();
    final rest = standing(tester);
    final box = tester.getRect(find.byType(CoinTable));
    final finger = await tester.startGesture(box.center);
    await finger.moveBy(const Offset(-40, 0));
    await finger.moveBy(const Offset(-100, 0));
    await tester.pump();
    final first = view(tester).day;
    expect(first, isNotNull);
    await finger.moveTo(box.centerLeft);
    await tester.pumpAndSettle();
    expect(view(tester).day, 0);
    // Everything that came in is still on the left on the first day.
    expect(standing(tester), (left: 20, saved: 0, gone: 0, hole: 0.0));

    await finger.up();
    await tester.pumpAndSettle();
    expect(view(tester).day, isNull);
    expect(standing(tester), rest);
  });

  testWidgets('a tap holds a day, and tapping it again lets go', (
    tester,
  ) async {
    await open(tester, home);
    await tester.pumpAndSettle();
    final at =
        tester.getRect(find.byType(CoinTable)).centerLeft + const Offset(40, 0);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(view(tester).day, isNotNull);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(view(tester).day, isNull);
  });

  testWidgets('every account opens from its own stack', (tester) async {
    await open(tester, accounts);
    await tester.pumpAndSettle();
    final model = tester
        .widget<AccountsCoins>(find.byType(AccountsCoins))
        .viewModel;
    for (final account in model.accounts) {
      final cell = find.byKey(ValueKey(account.id));
      await tester.ensureVisible(cell);
      await tester.pumpAndSettle();
      // The coins themselves, not only the words under it.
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

  testWidgets('a stack is one button that says its name and balance', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, accounts, seed: (ledger) => many(ledger, 2));
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.text('Account 1'));
    expect(node.label, contains('−2,100'));
    expect(node.flagsCollection.isButton, isTrue);
    handle.dispose();
  });
}
