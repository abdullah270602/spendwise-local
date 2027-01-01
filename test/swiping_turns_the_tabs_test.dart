import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/core/now.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/accounts/wallet/accounts_wallet.dart';
import 'package:spendwise/features/dashboard/coins/home_coins.dart';
import 'package:spendwise/features/dashboard/dashboard_screen.dart';
import 'package:spendwise/features/insights/insights_screen.dart';
import 'package:spendwise/features/shell/nav_bar.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';

/// A swipe goes to the tab beside this one, and the bar goes with the finger.
void main() {
  // A month with all of the demo's entries behind it.
  setUp(() => debugNow = DateTime(2026, 5, 31, 12));
  tearDown(() => debugNow = null);

  const pages = [DashboardScreen, LedgerScreen, InsightsScreen, AccountsWallet];
  const names = ['Home', 'Ledger', 'Insights', 'Accounts'];

  Future<void> open(WidgetTester tester, {bool still = false}) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ledger = LocalLedger.openInMemoryForTests()
      ..completeOnboarding()
      ..seedDemoData();
    addTearDown(ledger.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: SpendWiseShell(viewModel: SpendWiseController.forTests(ledger)),
      ),
    );
    await tester.pumpAndSettle();
  }

  void on(int tab) {
    for (var i = 0; i < pages.length; i++) {
      expect(
        find.byType(pages[i]),
        i == tab ? findsOneWidget : findsNothing,
        reason: '${names[i]} while on ${names[tab]}',
      );
      expect(
        find.descendant(of: find.byType(NavBar), matching: find.text(names[i])),
        i == tab ? findsOneWidget : findsNothing,
      );
    }
  }

  /// Low on the screen, where every tab has nothing of its own to drag.
  Future<void> swipe(WidgetTester tester, double by) async {
    await tester.flingFrom(const Offset(200, 700), Offset(by, 0), 1200);
    await tester.pumpAndSettle();
  }

  testWidgets('there and back, a tab at a time', (tester) async {
    await open(tester);
    on(0);
    for (final tab in [1, 2, 3]) {
      await swipe(tester, -200);
      on(tab);
    }
    await swipe(tester, -200);
    on(3);
    for (final tab in [2, 1, 0]) {
      await swipe(tester, 200);
      on(tab);
    }
    await swipe(tester, 200);
    on(0);
  });

  testWidgets('the bar is half way when the pages are', (tester) async {
    await open(tester);
    double wide(String name) => tester.getSize(find.byTooltip(name)).width;
    final open0 = wide('Home'), shut1 = wide('Ledger');
    final finger = await tester.startGesture(const Offset(300, 700));
    await finger.moveBy(const Offset(-30, 0));
    await finger.moveBy(const Offset(-393 / 2, 0));
    await tester.pump();
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(find.byType(LedgerScreen), findsOneWidget);
    expect(wide('Home'), lessThan(open0));
    expect(wide('Ledger'), greaterThan(shut1));

    // Thought better of it.
    await finger.moveBy(const Offset(180, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await finger.up();
    await tester.pumpAndSettle();
    on(0);
  });

  testWidgets('over the coins a swipe turns the page and a drag reads them', (
    tester,
  ) async {
    await open(tester);
    final coins = tester.getRect(find.byType(CoinTable)).center;
    final finger = await tester.startGesture(coins);
    await finger.moveBy(
      const Offset(-40, 0),
      timeStamp: const Duration(milliseconds: 200),
    );
    await finger.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(find.byType(LedgerScreen), findsNothing);
    expect(find.textContaining('Available, '), findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
    on(0);

    await tester.flingFrom(coins, const Offset(-200, 0), 2400);
    await tester.pumpAndSettle();
    on(1);
  });

  testWidgets('the bar still goes anywhere, and can be changed on the way', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Accounts'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // Not past the two between.
    expect(find.byType(LedgerScreen), findsNothing);
    expect(find.byType(InsightsScreen), findsNothing);
    await tester.tap(find.byTooltip('Ledger'));
    await tester.pumpAndSettle();
    on(1);
    await tester.tap(find.byTooltip('Home'));
    await tester.pumpAndSettle();
    on(0);
    await swipe(tester, -200);
    on(1);
  });

  testWidgets('without motion it is simply there', (tester) async {
    await open(tester, still: true);
    await tester.tap(find.byTooltip('Accounts'));
    await tester.pump();
    await tester.pump();
    on(3);
  });
}
