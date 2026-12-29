import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/accounts/accounts_shared.dart';
import 'package:spendwise/features/accounts/wallet/account_face.dart';
import 'package:spendwise/features/accounts/wallet/accounts_wallet.dart';
import 'package:spendwise/features/accounts/wallet/leather.dart';
import 'package:spendwise/features/subscriptions/renewal_tray.dart';
import 'package:spendwise/features/subscriptions/subscriptions_screen.dart';

/// With nothing in it, a screen that is a picture of a thing shows the thing,
/// empty.
void main() {
  Future<void> open(WidgetTester tester, Widget screen, double text) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(body: screen),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  SpendWiseController nothing() {
    final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    return SpendWiseController.forTests(ledger);
  }

  for (final text in [1.0, 2.0]) {
    testWidgets('the wallet is open and has no card, at ${text}x', (
      tester,
    ) async {
      final model = nothing();
      await open(tester, AccountsWallet(viewModel: model), text);
      expect(find.byType(EmptyWallet), findsOneWidget);
      expect(find.byType(AccountFace), findsNothing);
      expect(find.text('Accounts'), findsOneWidget);
      final add = find.text('Add your first account');
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      expect(add.hitTestable(), findsOneWidget);
    });

    testWidgets('the calendar of subscriptions has no coin, at ${text}x', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester, const SubscriptionsEmpty(), text);
      expect(find.byType(RenewalTray), findsOneWidget);
      expect(find.semantics.byLabel('Days ahead'), findsNothing);
      await tester.ensureVisible(find.text('No subscriptions found yet.'));
      await tester.tap(find.byType(RenewalTray), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  }

  testWidgets('the empty wallet is the colour its owner chose', (tester) async {
    WalletFront front() =>
        tester
                .widget<CustomPaint>(
                  find.byWidgetPredicate(
                    (it) => it is CustomPaint && it.painter is WalletFront,
                  ),
                )
                .painter!
            as WalletFront;
    final model = nothing();
    await open(tester, AccountsWallet(viewModel: model), 1);
    expect(front().leather, Leather.cream.color);
    final other = Leather.values.firstWhere((it) => it != Leather.cream);
    model.setViewPreference(Leather.key(savings: false), other.name);
    await open(tester, AccountsWallet(viewModel: model), 1);
    expect(front().leather, other.color);
    Leather.wear(nothing());
  });
}
