import 'dart:typed_data';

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
import 'package:spendwise/features/looks/wallet/accounts_wallet.dart';
import 'package:spendwise/features/looks/wallet/card_pocket.dart';
import 'package:spendwise/features/looks/wallet/card_tint.dart';
import 'package:spendwise/features/looks/wallet/home_wallet.dart';

/// Wallet draws the month as banknotes and the accounts as cards. A picture
/// has no text to be wrong in, so what it claims is held here.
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
    final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    seed == null ? ledger.seedDemoData() : seed(ledger);
    final model = SpendWiseController.forTests(ledger)
      ..setViewPreference('tour_seen', 'true')
      ..setViewPreference('look_home', Look.wallet.name);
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
  Widget accounts(SpendWiseController model) =>
      AccountsWallet(viewModel: model);
  MonthView view(WidgetTester tester) =>
      tester.widget<HomeWallet>(find.byType(HomeWallet)).view;
  double level(WidgetTester tester) =>
      tester.state<MonthWalletState>(find.byType(MonthWallet)).level;
  CardPocketState pocket(WidgetTester tester) =>
      tester.state<CardPocketState>(find.byType(CardPocket).first);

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

  void cards(LocalLedger ledger, int count, {bool saved = false}) {
    for (var i = 0; i < count; i++) {
      ledger.addAccount(
        name: i == 3 ? 'An everyday account with a long name' : 'Account $i',
        type: saved || (i > 3 && i.isEven)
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
        expect(find.byType(MonthWallet), findsOneWidget);
        for (final count in [1, 2, 6, 12]) {
          await tester.pumpWidget(const SizedBox());
          await open(
            tester,
            accounts,
            ground: ground,
            text: text,
            seed: (ledger) => cards(ledger, count),
          );
          await tester.pumpAndSettle();
          expect(find.text('Account 0'), findsOneWidget);
          if (count > 1) expect(find.text('−2,100'), findsWidgets);
          await tester.ensureVisible(find.textContaining(' out').first);
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining(' out').first);
          await tester.pumpAndSettle();
          expect(pocket(tester).out, 1);
        }
      });
    }
  }

  testWidgets('savings alone still have a pocket to be in', (tester) async {
    await open(
      tester,
      accounts,
      seed: (ledger) => cards(ledger, 2, saved: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('Account 0'), findsOneWidget);
    expect(find.text('Savings'), findsWidgets);
  });

  testWidgets('the notes left are the share still there', (tester) async {
    await open(
      tester,
      home,
      seed: (ledger) => month(ledger, received: 8000000, spent: 2000000),
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(level(tester), lessThan(.2));
    await tester.pumpAndSettle();
    expect(level(tester), closeTo(.75, .001));
  });

  testWidgets('overspent and nothing received leave only a receipt', (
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
    expect(find.text('Nothing has come in yet.'), findsOneWidget);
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

    await tester.pumpWidget(const SizedBox());
    await open(tester, accounts, still: true);
    await tester.tap(find.text('Take cards out').first);
    await tester.pump();
    expect(pocket(tester).out, 1);
  });

  testWidgets('a finger holds a day and letting go gives today back', (
    tester,
  ) async {
    await open(tester, home);
    await tester.pumpAndSettle();
    final rest = level(tester);
    final box = tester.getRect(find.byType(MonthWallet));
    final finger = await tester.startGesture(box.center);
    await finger.moveBy(const Offset(-40, 0));
    await finger.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(view(tester).day, isNotNull);
    await finger.moveTo(box.centerLeft);
    await tester.pumpAndSettle();
    expect(view(tester).day, 0);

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
        tester.getRect(find.byType(MonthWallet)).centerLeft +
        const Offset(56, 0);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(view(tester).day, isNotNull);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(view(tester).day, isNull);
  });

  testWidgets('every account opens from its own card', (tester) async {
    final model = await open(tester, accounts);
    await tester.pumpAndSettle();
    for (final account in model.accounts) {
      final name = find
          .descendant(
            of: find.byKey(ValueKey(account.id)),
            matching: find.textContaining(account.name),
          )
          .first;
      await tester.ensureVisible(name);
      await tester.pumpAndSettle();
      await tester.tap(name);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AccountScreen>(find.byType(AccountScreen)).account.id,
        account.id,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the cards can be turned back half way, and pulled by hand', (
    tester,
  ) async {
    await open(tester, accounts);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take cards out').first);
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(pocket(tester).out, inExclusiveRange(.1, .9));
    await tester.tap(find.text('Put cards back').first);
    await tester.pumpAndSettle();
    expect(pocket(tester).out, 0);

    await tester.drag(
      find.text('Take cards out').first,
      const Offset(0, 120),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(pocket(tester).out, 1);
  });

  testWidgets('larger type makes room for itself while the pocket is up', (
    tester,
  ) async {
    await open(tester, accounts);
    await tester.pumpAndSettle();
    final before = tester.getSize(find.byType(CardPocket).first).height;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(CardPocket).first).height,
      greaterThan(before),
    );
  });

  testWidgets('a card is one button that says its name and balance', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, accounts, seed: (ledger) => cards(ledger, 2));
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.text('Account 1'));
    expect(node.label, contains('−2,100'));
    expect(node.flagsCollection.isButton, isTrue);
    handle.dispose();
  });

  test('a yellow bank is not olive, and red with yellow is red', () {
    Uint8List pixels(List<(int, List<int>)> parts) => Uint8List.fromList([
      for (final (count, rgb) in parts)
        for (var i = 0; i < count; i++) ...[...rgb, 255],
    ]);
    const yellow = [255, 210, 0], red = [217, 35, 46], black = [17, 17, 17];
    double hue(Uint8List icon) =>
        HSLColor.fromColor(cardColor(dominant(icon)!)).hue;
    expect(
      hue(pixels([(78, yellow), (22, red)])),
      anyOf(lessThan(12), greaterThan(345)),
    );
    expect(hue(pixels([(78, yellow), (22, black)])), inInclusiveRange(20, 33));
  });

  test('ink reads on every card', () {
    for (final ground in Ground.all) {
      ground.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark;
      for (var hue = 0.0; hue < 360; hue += 15) {
        final card = cardColor(HSVColor.fromAHSV(1, hue, .9, .9).toColor());
        expect(
          contrastRatio(
            Ground.graphite.fg,
            Color.lerp(card, Colors.white, .13)!,
          ),
          greaterThan(4.5),
          reason: '${ground.id} $hue',
        );
      }
    }
    SpendWiseTheme.dark;
  });
}
