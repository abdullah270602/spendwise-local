import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/accounts/wallet/accounts_wallet.dart';
import 'package:spendwise/features/accounts/wallet/leather.dart';
import 'package:spendwise/features/settings/appearance_screen.dart';

import 'support/fonts.dart';
import 'support/three_currencies.dart';

void main() {
  setUpAll(loadGlaze);
  tearDown(() {
    Leather.everyday = Leather.cream;
    Leather.savings = Leather.graphite;
  });

  Future<void> show(WidgetTester tester, Widget child, double text) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(theme: SpendWiseTheme.dark, home: child),
    );
    await tester.pumpAndSettle();
  }

  /// The leather of each wallet's front, as it is on the screen.
  Map<bool, Color> fronts(WidgetTester tester) => {
    for (final paint in tester.widgetList<CustomPaint>(
      find.byType(CustomPaint, skipOffstage: false),
    ))
      if (paint.painter case final WalletFront front)
        front.savings: front.leather,
  };

  for (final text in [1.0, 2.0]) {
    testWidgets('each wallet is chosen by itself, text at $text', (
      tester,
    ) async {
      final model = SpendWiseController.forTests(threeCurrencies());
      addTearDown(model.dispose);
      await show(tester, AppearanceScreen(viewModel: model), text);
      final row = find.text('Savings wallet');
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Dark grey'), findsOneWidget);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(fronts(tester), {
        false: Leather.cream.color,
        true: Leather.graphite.color,
      });

      final navy = find.text('Ink navy');
      await tester.scrollUntilVisible(
        navy,
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(navy);
      await tester.pumpAndSettle();
      // The preview is drawn again, and only the one that was asked about.
      expect(fronts(tester), {
        false: Leather.cream.color,
        true: Leather.navy.color,
      });
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Ink navy'), findsOneWidget);

      // As it is after the app has been closed: only what was kept is known.
      Leather.savings = Leather.graphite;
      await show(
        tester,
        Scaffold(body: AccountsWallet(viewModel: model)),
        text,
      );
      expect(fronts(tester)[true], Leather.navy.color);
      expect(fronts(tester)[false], Leather.cream.color);
    });
  }

  testWidgets('a leather nobody knows is the one it came with', (tester) async {
    final model = SpendWiseController.forTests(threeCurrencies());
    addTearDown(model.dispose);
    model.setViewPreference(Leather.key(savings: true), 'crocodile');
    Leather.wear(model);
    expect(Leather.savings, Leather.graphite);
  });
}
